const std = @import("std");
const abi = @import("abi.zig");
const win = abi.win;

pub const panic = abi.panic;
const Identity = @import("credentials.zig").Identity;

const Status = i32;
const ok: Status = 0;
const incomplete = abi.hresult(0x80090318);
const internal_error = abi.hresult(0x80090304);
const invalid_token = abi.hresult(0x80090308);
const buffer_too_small = abi.hresult(0x80090321);
const unsupported = abi.hresult(0x80090302);
const expired: Status = 0x00090317;
const continuing: Status = 0x00090312;
const complete_needed: Status = 0x00090313;
const complete_and_continue: Status = 0x00090314;
const rehandshake: Status = 0x00090321;
const tls13_server = 0x00001000;
const max_token = 256 * 1024;
const max_frame = 64 * 1024;

const Result = enum(c_uint) {
    success,
    continue_handshake,
    incomplete_message,
    closed,
    renegotiate,
    failure,
};

const Step = extern struct {
    result: Result = .failure,
    status: Status = internal_error,
    consumed: u32 = 0,
    bytes: ?[*]u8 = null,
    count: u32 = 0,

    fn failed(status: Status) Step {
        return .{ .status = status };
    }

    fn reject(self: *Step, status: Status) void {
        self.* = failed(status);
    }
};

const Mode = enum { http1, http2, negotiated };
const Session = struct {
    token: [*]u8,
    mode: Mode,
    context: win.CtxtHandle = .{ .dwLower = std.math.maxInt(usize), .dwUpper = std.math.maxInt(usize) },
    started: bool = false,
    sizes: win.SecPkgContext_StreamSizes = std.mem.zeroes(win.SecPkgContext_StreamSizes),
    frame_capacity: u32 = 0,
    protocol: c_int = 0,
    uses_tls13: bool = false,
    closed: bool = false,

    fn updateNegotiatedState(self: *Session) Status {
        var sizes: win.SecPkgContext_StreamSizes = undefined;
        var status = win.QueryContextAttributesW(&self.context, win.SECPKG_ATTR_STREAM_SIZES, &sizes);
        if (status != ok) return status;
        const framed = @as(u64, sizes.cbHeader) + sizes.cbMaximumMessage + sizes.cbTrailer;
        if (sizes.cbMaximumMessage == 0 or framed > max_frame) return invalid_token;

        var info: win.SecPkgContext_ConnectionInfo = undefined;
        status = win.QueryContextAttributesW(&self.context, win.SECPKG_ATTR_CONNECTION_INFO, &info);
        if (status != ok) return status;
        if (info.dwProtocol != win.SP_PROT_TLS1_2_SERVER and info.dwProtocol != tls13_server)
            return unsupported;

        var selected: win.SecPkgContext_ApplicationProtocol = undefined;
        status = win.QueryContextAttributesW(&self.context, win.SECPKG_ATTR_APPLICATION_PROTOCOL, &selected);
        if (status != ok) return status;
        const protocol = negotiatedProtocol(self.mode, selected);
        // The HTTP parser selected by the initial ALPN cannot change in flight.
        if (protocol == 0 or (self.protocol != 0 and self.protocol != protocol)) return invalid_token;
        self.uses_tls13 = info.dwProtocol == tls13_server;
        self.sizes = sizes;
        self.frame_capacity = @intCast(framed);
        self.protocol = protocol;
        return ok;
    }

    fn acceptToken(self: *Session, identity: *Identity, input: ?*win.SecBufferDesc) Step {
        if (!identity.acquired) return Step.failed(invalid_token);
        var token = buffer(win.SECBUFFER_TOKEN, self.token, max_token);
        var output = descriptor((&token)[0..1]);
        const flags = win.ASC_REQ_SEQUENCE_DETECT | win.ASC_REQ_REPLAY_DETECT |
            win.ASC_REQ_CONFIDENTIALITY | win.ASC_REQ_EXTENDED_ERROR | win.ASC_REQ_STREAM;
        var attributes: win.ULONG = 0;
        var status = win.AcceptSecurityContext(&identity.credentials, if (self.started) &self.context else null, input, flags, win.SECURITY_NATIVE_DREP, &self.context, &output, &attributes, null);
        if (status == complete_needed or status == complete_and_continue) {
            const completed = win.CompleteAuthToken(&self.context, &output);
            status = if (completed != ok) completed else if (status == complete_needed) ok else continuing;
        }
        // SSPI can leave cbBuffer at its input capacity on incomplete input.
        if (status == expired) return .{ .result = .closed, .status = status };
        if (status != ok and status != continuing) {
            if (status == incomplete) return .{ .result = .incomplete_message, .status = status };
            return Step.failed(status);
        }
        const bytes = view(self.token[0..max_token], token) orelse return Step.failed(invalid_token);
        self.started = true;
        return .{
            .result = if (status == ok) .success else .continue_handshake,
            .status = status,
            .bytes = if (bytes.len == 0) null else bytes.ptr,
            .count = @intCast(bytes.len),
        };
    }
};

fn buffer(kind: u32, bytes: ?[*]u8, count: u32) win.SecBuffer {
    return .{ .cbBuffer = count, .BufferType = kind, .pvBuffer = @ptrCast(bytes) };
}

fn descriptor(buffers: []win.SecBuffer) win.SecBufferDesc {
    return .{ .ulVersion = win.SECBUFFER_VERSION, .cBuffers = @intCast(buffers.len), .pBuffers = buffers.ptr };
}

fn alpn(mode: Mode, storage: *[32]u8) []u8 {
    const names = switch (mode) {
        .http1 => "\x08http/1.1",
        .http2 => "\x02h2",
        .negotiated => "\x02h2\x08http/1.1",
    };
    const extension_offset = @offsetOf(win.SEC_APPLICATION_PROTOCOLS, "ProtocolLists");
    const names_offset = extension_offset + @offsetOf(win.SEC_APPLICATION_PROTOCOL_LIST, "ProtocolList");
    const header_size = names_offset - extension_offset;
    std.mem.writeInt(u32, storage[0..4], @intCast(header_size + names.len), .little);
    std.mem.writeInt(u32, storage[extension_offset..][0..4], win.SecApplicationProtocolNegotiationExt_ALPN, .little);
    std.mem.writeInt(u16, storage[names_offset - 2 ..][0..2], @intCast(names.len), .little);
    @memcpy(storage[names_offset..][0..names.len], names);
    return storage[0 .. names_offset + names.len];
}

fn negotiatedProtocol(mode: Mode, selected: win.SecPkgContext_ApplicationProtocol) c_int {
    if (selected.ProtoNegoStatus == win.SecApplicationProtocolNegotiationStatus_None)
        return if (mode == .http2) 0 else 1;
    if (selected.ProtoNegoStatus != win.SecApplicationProtocolNegotiationStatus_Success or
        selected.ProtoNegoExt != win.SecApplicationProtocolNegotiationExt_ALPN) return 0;
    const name = selected.ProtocolId[0..selected.ProtocolIdSize];
    if (mode != .http1 and std.mem.eql(u8, name, "h2")) return 2;
    if (mode != .http2 and std.mem.eql(u8, name, "http/1.1")) return 1;
    return 0;
}

fn consumedBytes(buffers: []const win.SecBuffer, size: u32) ?u32 {
    var extra: ?u32 = null;
    for (buffers) |item| {
        if (item.BufferType & ~@as(u32, win.SECBUFFER_ATTRMASK) != win.SECBUFFER_EXTRA) continue;
        if (extra != null or item.cbBuffer > size) return null;
        extra = item.cbBuffer;
    }
    return size - (extra orelse 0);
}

// SSPI returns views into caller-owned record storage. Validate every returned
// view before Swift copies plaintext or Zig compacts an encrypted record.
fn view(storage: []u8, item: win.SecBuffer) ?[]u8 {
    if (item.cbBuffer == 0) return storage[0..0];
    const start = @intFromPtr(storage.ptr);
    const address = @intFromPtr(item.pvBuffer orelse return null);
    if (address < start) return null;
    const offset = address - start;
    if (offset > storage.len or item.cbBuffer > storage.len - offset) return null;
    return storage[offset..][0..item.cbBuffer];
}

export fn wpk_win_session_size() usize {
    return @sizeOf(Session) + max_token;
}

export fn wpk_win_tls_session_create(session: *Session, mode: c_int) ?*Session {
    const selected: Mode = switch (mode) {
        0 => .http1,
        1 => .http2,
        2 => .negotiated,
        else => return null,
    };
    const base: [*]u8 = @ptrCast(session);
    session.* = .{ .mode = selected, .token = base + @sizeOf(Session) };
    return session;
}

export fn wpk_win_tls_session_free(session: *Session) void {
    const invalid = std.math.maxInt(usize);
    if (session.context.dwLower != invalid and session.context.dwUpper != invalid)
        _ = win.DeleteSecurityContext(&session.context);
}

export fn wpk_win_tls_handshake(session: *Session, identity: *Identity, input: ?[*]u8, size: u32) Step {
    if (session.closed or size == 0 or size > max_token or input == null) return Step.failed(invalid_token);
    var storage: [32]u8 align(@alignOf(u32)) = @splat(0);
    var buffers = [_]win.SecBuffer{
        buffer(win.SECBUFFER_TOKEN, input, size),
        buffer(win.SECBUFFER_EMPTY, null, 0),
        buffer(win.SECBUFFER_EMPTY, null, 0),
    };
    if (!session.started) {
        const protocols = alpn(session.mode, &storage);
        buffers[2] = buffer(win.SECBUFFER_APPLICATION_PROTOCOLS, protocols.ptr, @intCast(protocols.len));
    }
    var input_descriptor = descriptor(&buffers);
    var step = session.acceptToken(identity, &input_descriptor);
    if (step.result == .success or step.result == .continue_handshake)
        step.consumed = consumedBytes(&buffers, size) orelse {
            step.reject(invalid_token);
            return step;
        };
    if (step.result == .success) {
        const status = session.updateNegotiatedState();
        if (status != ok) step.reject(status);
    }
    return step;
}

export fn wpk_win_tls_shutdown(session: *Session, identity: *Identity) Step {
    if (session.protocol == 0 or session.closed) return Step.failed(invalid_token);
    session.closed = true;
    var shutdown: win.ULONG = win.SCHANNEL_SHUTDOWN;
    var token = buffer(win.SECBUFFER_TOKEN, @ptrCast(&shutdown), @sizeOf(win.ULONG));
    var input = descriptor((&token)[0..1]);
    const status = win.ApplyControlToken(&session.context, &input);
    return if (status == ok) session.acceptToken(identity, null) else Step.failed(status);
}

export fn wpk_win_tls_decrypt(session: *Session, input: ?[*]u8, size: u32) Step {
    if (session.protocol == 0 or session.closed or size == 0 or size > max_frame)
        return Step.failed(invalid_token);
    const bytes = (input orelse return Step.failed(invalid_token))[0..size];
    var buffers = [_]win.SecBuffer{
        buffer(win.SECBUFFER_DATA, input, size), buffer(win.SECBUFFER_EMPTY, null, 0),
        buffer(win.SECBUFFER_EMPTY, null, 0),    buffer(win.SECBUFFER_EMPTY, null, 0),
    };
    var input_descriptor = descriptor(&buffers);
    const status = win.DecryptMessage(&session.context, &input_descriptor, 0, null);
    var step = Step{
        .status = status,
        .result = switch (status) {
            ok => .success,
            expired => .closed,
            rehandshake => if (session.uses_tls13) .renegotiate else return Step.failed(unsupported),
            incomplete => return .{ .status = incomplete, .result = .incomplete_message },
            else => return Step.failed(status),
        },
        .consumed = consumedBytes(&buffers, size) orelse return Step.failed(invalid_token),
    };
    if (status == ok) {
        for (buffers) |item| {
            if (item.BufferType & ~@as(u32, win.SECBUFFER_ATTRMASK) != win.SECBUFFER_DATA or item.cbBuffer == 0) continue;
            if (step.bytes != null) return Step.failed(invalid_token);
            const plaintext = view(bytes, item) orelse return Step.failed(invalid_token);
            step.bytes = plaintext.ptr;
            step.count = @intCast(plaintext.len);
        }
    }
    return step;
}

export fn wpk_win_tls_frame_capacity(session: *const Session) u32 {
    return session.frame_capacity;
}
export fn wpk_win_tls_message_capacity(session: *const Session) u32 {
    return session.sizes.cbMaximumMessage;
}
export fn wpk_win_tls_protocol(session: *const Session) c_int {
    return session.protocol;
}

export fn wpk_win_tls_encrypt(session: *Session, output: ?[*]u8, capacity: u32, plain: ?[*]const u8, size: u32, used: *u32) i32 {
    used.* = 0;
    if (session.protocol == 0 or session.closed or size == 0) return invalid_token;
    const header = session.sizes.cbHeader;
    const trailer = session.sizes.cbTrailer;
    if (size > session.sizes.cbMaximumMessage or capacity < header + size + trailer)
        return buffer_too_small;
    const output_storage = (output orelse return invalid_token)[0..capacity];
    const message = (plain orelse return invalid_token)[0..size];
    const payload = output_storage[header..][0..size];
    // Copy before encryption and tolerate overlap at the ABI boundary.
    if (@intFromPtr(payload.ptr) <= @intFromPtr(message.ptr))
        std.mem.copyForwards(u8, payload, message)
    else
        std.mem.copyBackwards(u8, payload, message);
    const storage = [_][]u8{
        output_storage[0..header], payload, output_storage[header + size ..][0..trailer],
    };
    var buffers = [_]win.SecBuffer{
        buffer(win.SECBUFFER_STREAM_HEADER, storage[0].ptr, header),
        buffer(win.SECBUFFER_DATA, storage[1].ptr, size),
        buffer(win.SECBUFFER_STREAM_TRAILER, storage[2].ptr, trailer),
        buffer(win.SECBUFFER_EMPTY, null, 0),
    };
    var output_descriptor = descriptor(&buffers);
    const status = win.EncryptMessage(&session.context, 0, &output_descriptor, 0);
    if (status != ok) return status;

    var parts: [3][]u8 = undefined;
    for (buffers[0..3], storage, 0..) |item, original, index| {
        parts[index] = view(original, item) orelse return invalid_token;
    }
    var offset: usize = 0;
    for (parts) |part| {
        std.mem.copyForwards(u8, output_storage[offset..][0..part.len], part);
        offset += part.len;
    }
    used.* = @intCast(offset);
    return ok;
}

test "SSPI buffer views must stay in the caller's allocation" {
    var bytes: [32]u8 = @splat(0);
    try std.testing.expect(view(&bytes, buffer(win.SECBUFFER_DATA, bytes[24..].ptr, 9)) == null);
    try std.testing.expectEqual(@as(usize, 8), view(&bytes, buffer(win.SECBUFFER_DATA, bytes[24..].ptr, 8)).?.len);
    try std.testing.expect(consumedBytes(&.{buffer(win.SECBUFFER_EXTRA, null, 33)}, 32) == null);
    try std.testing.expect(consumedBytes(&.{ buffer(win.SECBUFFER_EXTRA, null, 1), buffer(win.SECBUFFER_EXTRA, null, 2) }, 32) == null);
}
