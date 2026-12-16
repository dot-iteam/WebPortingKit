// A single process-wide IOCP drains overlapped Winsock operations. The socket
// lock serializes handle publication, submission, completion bookkeeping and
// close. Swift keeps socket and operation storage alive through the callback.
const std = @import("std");
const abi = @import("abi.zig");
const win = abi.win;

pub const panic = abi.panic;

const max_chunk = 64 * 1024;
const address_capacity = @sizeOf(win.SOCKADDR_STORAGE) + 16;
// An inherited socket would keep the port open after the server closed it.
const socket_flags = win.WSA_FLAG_OVERLAPPED | win.WSA_FLAG_NO_HANDLE_INHERIT;

const AcceptCallback = *const fn (?*anyopaque, u32, ?*Socket) callconv(.c) void;
const IOCallback = *const fn (?*anyopaque, u32, ?[*]const u8, u32) callconv(.c) void;
const Lane = enum { accept, read, write };

const Socket = struct {
    lock: win.SRWLOCK = std.mem.zeroes(win.SRWLOCK),
    handle: win.SOCKET,
    family: c_int,
    accept_ex: win.LPFN_ACCEPTEX = null,
    accepting: ?*Operation = null,
    pending: std.EnumSet(Lane) = .{},
    writer_claimed: bool = false,

    fn register(socket: *Socket, handle: win.SOCKET, family: c_int, failure: *u32) ?*Socket {
        if (win.CreateIoCompletionPort(@ptrFromInt(handle), completion_port, 0, 0) == null) {
            failure.* = win.GetLastError();
            return null;
        }
        socket.* = .{ .handle = handle, .family = family };
        return socket;
    }

    fn close(self: *Socket) void {
        win.AcquireSRWLockExclusive(&self.lock);
        defer win.ReleaseSRWLockExclusive(&self.lock);
        if (self.handle == win.INVALID_SOCKET) return;
        const handle = self.handle;
        self.handle = win.INVALID_SOCKET;
        if (self.accepting) |operation| operation.closeClient();
        _ = win.closesocket(handle);
    }

    fn begin(self: *Socket, lane: Lane) u32 {
        if (self.handle == win.INVALID_SOCKET) return win.ERROR_OPERATION_ABORTED;
        if (self.pending.contains(lane)) return win.WSAEINPROGRESS;
        self.pending.insert(lane);
        return 0;
    }

    fn complete(self: *Socket, lane: Lane) void {
        win.AcquireSRWLockExclusive(&self.lock);
        defer win.ReleaseSRWLockExclusive(&self.lock);
        if (lane == .accept) self.accepting = null;
        self.pending.remove(lane);
    }

    fn adopt(self: *Socket, destination: *Socket, handle: win.SOCKET, failure: *u32) ?*Socket {
        win.AcquireSRWLockShared(&self.lock);
        defer win.ReleaseSRWLockShared(&self.lock);
        if (self.handle == win.INVALID_SOCKET) {
            failure.* = win.ERROR_OPERATION_ABORTED;
            return null;
        }
        if (win.setsockopt(handle, win.SOL_SOCKET, win.SO_UPDATE_ACCEPT_CONTEXT, @ptrCast(&self.handle), @sizeOf(win.SOCKET)) != 0) {
            failure.* = abi.lastSocketError();
            return null;
        }
        const enabled: win.BOOL = 1;
        if (win.setsockopt(handle, win.IPPROTO_TCP, win.TCP_NODELAY, @ptrCast(&enabled), @sizeOf(win.BOOL)) != 0) {
            failure.* = abi.lastSocketError();
            return null;
        }
        return register(destination, handle, self.family, failure);
    }
};

const Operation = struct {
    overlapped: win.OVERLAPPED = std.mem.zeroes(win.OVERLAPPED),
    socket: *Socket,
    lane: Lane,
    context: ?*anyopaque,
    notification: union(enum) { accept: AcceptCallback, io: IOCallback },
    client: win.SOCKET = win.INVALID_SOCKET,
    destination: ?*Socket = null,
    storage: []u8,
    buffer: win.WSABUF,

    fn init(operation: *Operation, socket: *Socket, lane: Lane, context: ?*anyopaque, capacity: u32) void {
        // The caller reserves capacity bytes immediately after the operation.
        const base: [*]u8 = @ptrCast(operation);
        const storage = base[@sizeOf(Operation)..][0..capacity];
        operation.* = .{
            .socket = socket,
            .lane = lane,
            .context = context,
            .notification = undefined,
            .storage = storage,
            .buffer = .{ .len = capacity, .buf = @ptrCast(storage.ptr) },
        };
    }

    fn closeClient(self: *Operation) void {
        if (self.client == win.INVALID_SOCKET) return;
        _ = win.closesocket(self.client);
        self.client = win.INVALID_SOCKET;
    }

    fn finish(self: *Operation, status: u32, count: u32) void {
        self.socket.complete(self.lane);
        switch (self.notification) {
            .accept => |notify| {
                var failure = status;
                const accepted = if (failure == 0) self.socket.adopt(self.destination.?, self.client, &failure) else null;
                if (accepted != null) {
                    self.client = win.INVALID_SOCKET;
                } else {
                    // Finish releasing the accept socket before Swift can rebind.
                    self.closeClient();
                }
                notify(self.context, failure, accepted);
            },
            .io => |notify| {
                const failure = if (count <= self.storage.len) status else win.ERROR_INVALID_DATA;
                const bytes = if (failure == 0 and self.lane == .read and count != 0) self.storage.ptr else null;
                notify(self.context, failure, bytes, if (failure == 0) count else 0);
            },
        }
    }

    fn submit(self: *Operation) void {
        // Keep the handle stable until Winsock has accepted the overlapped
        // request. A synchronous success also posts a completion packet.
        const socket = self.socket;
        win.AcquireSRWLockExclusive(&socket.lock);
        const validation = socket.begin(self.lane);
        if (validation != 0) {
            win.ReleaseSRWLockExclusive(&socket.lock);
            self.closeClient();
            switch (self.notification) {
                .accept => |notify| notify(self.context, validation, null),
                .io => |notify| notify(self.context, validation, null, 0),
            }
            return;
        }
        const submitted = switch (self.lane) {
            .accept => blk: {
                socket.accepting = self;
                break :blk submitAccept(self, socket);
            },
            .read => blk: {
                var flags: win.DWORD = 0;
                break :blk win.WSARecv(socket.handle, &self.buffer, 1, null, &flags, &self.overlapped, null) == 0;
            },
            .write => win.WSASend(socket.handle, &self.buffer, 1, null, 0, &self.overlapped, null) == 0,
        };
        const status: u32 = if (submitted) win.WSA_IO_PENDING else abi.lastSocketError();
        win.ReleaseSRWLockExclusive(&socket.lock);
        if (status != win.WSA_IO_PENDING) self.finish(status, 0);
    }

    fn submitAccept(self: *Operation, socket: *Socket) bool {
        const accept_ex = socket.accept_ex orelse {
            win.WSASetLastError(win.WSAEINVAL);
            return false;
        };
        var transferred: win.DWORD = 0;
        return accept_ex(socket.handle, self.client, self.storage.ptr, 0, address_capacity, address_capacity, &transferred, &self.overlapped) != 0;
    }
};

var initialization: win.INIT_ONCE = std.mem.zeroes(win.INIT_ONCE);
var completion_port: win.HANDLE = null;

fn drain(argument: win.LPVOID) callconv(.winapi) win.DWORD {
    while (true) {
        var count: win.DWORD = 0;
        var key: win.ULONG_PTR = 0;
        var overlapped: win.LPOVERLAPPED = null;
        const success = win.GetQueuedCompletionStatus(argument, &count, &key, &overlapped, win.INFINITE) != 0;
        const status = if (success) 0 else win.GetLastError();
        const completed: *win.OVERLAPPED = overlapped orelse return status;
        const operation: *Operation = @fieldParentPtr("overlapped", completed);
        operation.finish(status, count);
    }
}

fn initialize(_: win.PINIT_ONCE, _: win.PVOID, _: [*c]win.PVOID) callconv(.winapi) win.BOOL {
    var info: win.WSADATA = undefined;
    const startup = win.WSAStartup(0x0202, &info);
    if (startup != 0) {
        win.SetLastError(@bitCast(startup));
        return 0;
    }
    const port = win.CreateIoCompletionPort(win.INVALID_HANDLE_VALUE, null, 0, 1) orelse {
        const failure = win.GetLastError();
        _ = win.WSACleanup();
        win.SetLastError(failure);
        return 0;
    };
    const worker = win.CreateThread(null, 0, drain, port, 0, null) orelse {
        const failure = win.GetLastError();
        _ = win.CloseHandle(port);
        _ = win.WSACleanup();
        win.SetLastError(failure);
        return 0;
    };
    completion_port = port;
    _ = win.CloseHandle(worker);
    return 1;
}

export fn wpk_win_socket_size() usize {
    return @sizeOf(Socket);
}

export fn wpk_win_operation_size() usize {
    return @sizeOf(Operation) + 2 * address_capacity;
}

export fn wpk_win_listen(destination: *Socket, host: ?[*:0]const u8, port: u16, bound: *u16, failure: *u32) ?*Socket {
    bound.* = 0;
    failure.* = win.WSAEINVAL;
    const name = host orelse return null;
    if (name[0] == 0) return null;
    if (win.InitOnceExecuteOnce(&initialization, initialize, null, null) == 0) {
        failure.* = win.GetLastError();
        return null;
    }
    var service_buffer: [6]u8 = undefined;
    const service = std.fmt.bufPrintSentinel(&service_buffer, "{d}", .{port}, 0) catch return null;
    var hints = std.mem.zeroes(win.addrinfo);
    hints.ai_family = win.AF_UNSPEC;
    hints.ai_socktype = win.SOCK_STREAM;
    hints.ai_protocol = win.IPPROTO_TCP;
    var addresses: [*c]win.addrinfo = null;
    const resolved = win.getaddrinfo(name, service.ptr, &hints, &addresses);
    if (resolved != 0) {
        failure.* = @bitCast(resolved);
        return null;
    }
    defer win.freeaddrinfo(addresses);
    var address = addresses;
    failure.* = win.WSAEADDRNOTAVAIL;
    while (address != null) : (address = address.*.ai_next) {
        if (address.*.ai_family != win.AF_INET and address.*.ai_family != win.AF_INET6) continue;
        const handle = win.WSASocketW(address.*.ai_family, win.SOCK_STREAM, win.IPPROTO_TCP, null, 0, socket_flags);
        if (handle == win.INVALID_SOCKET) {
            failure.* = abi.lastSocketError();
            continue;
        }
        const socket = configureListener(destination, handle, address, bound, failure) orelse {
            _ = win.closesocket(handle);
            continue;
        };
        return socket;
    }
    return null;
}

fn configureListener(destination: *Socket, handle: win.SOCKET, address: *const win.addrinfo, bound: *u16, failure: *u32) ?*Socket {
    const exclusive: win.BOOL = 1;
    var local: win.SOCKADDR_STORAGE = undefined;
    var local_size: c_int = @sizeOf(win.SOCKADDR_STORAGE);
    var accept_guid: win.GUID = .{ .Data1 = 0xb5367df1, .Data2 = 0xcbac, .Data3 = 0x11cf, .Data4 = .{ 0x95, 0xca, 0x00, 0x80, 0x5f, 0x48, 0xa1, 0x92 } };
    var accept_ex: win.LPFN_ACCEPTEX = null;
    var count: win.DWORD = 0;
    if (win.setsockopt(handle, win.SOL_SOCKET, win.SO_EXCLUSIVEADDRUSE, @ptrCast(&exclusive), @sizeOf(win.BOOL)) != 0 or
        win.bind(handle, address.ai_addr, @intCast(address.ai_addrlen)) != 0 or
        win.listen(handle, win.SOMAXCONN) != 0 or
        win.getsockname(handle, @ptrCast(&local), &local_size) != 0 or
        win.WSAIoctl(handle, win.SIO_GET_EXTENSION_FUNCTION_POINTER, &accept_guid, @sizeOf(win.GUID), @ptrCast(&accept_ex), @sizeOf(win.LPFN_ACCEPTEX), &count, null, null) != 0)
    {
        failure.* = abi.lastSocketError();
        return null;
    }
    const socket = Socket.register(destination, handle, address.ai_family, failure) orelse return null;
    socket.accept_ex = accept_ex;
    // Winsock places the network-order port after the family in both sockaddr layouts.
    const AddressPrefix = extern struct { family: u16, port: u16 };
    const prefix: *const AddressPrefix = @ptrCast(&local);
    bound.* = win.ntohs(prefix.port);
    failure.* = 0;
    return socket;
}

export fn wpk_win_accept(socket: *Socket, operation: *Operation, destination: *Socket, context: ?*anyopaque, notify: AcceptCallback) void {
    operation.init(socket, .accept, context, 2 * address_capacity);
    operation.destination = destination;
    operation.notification = .{ .accept = notify };
    operation.client = win.WSASocketW(socket.family, win.SOCK_STREAM, win.IPPROTO_TCP, null, 0, socket_flags);
    if (operation.client == win.INVALID_SOCKET) {
        const failure = abi.lastSocketError();
        notify(context, failure, null);
        return;
    }
    operation.submit();
}

export fn wpk_win_read(socket: *Socket, operation: *Operation, capacity: u32, context: ?*anyopaque, notify: IOCallback) void {
    if (capacity == 0 or capacity > max_chunk) {
        notify(context, win.WSAEINVAL, null, 0);
        return;
    }
    operation.init(socket, .read, context, capacity);
    operation.notification = .{ .io = notify };
    operation.submit();
}

export fn wpk_win_write(socket: *Socket, operation: *Operation, bytes: ?[*]const u8, count: u32, context: ?*anyopaque, notify: IOCallback) void {
    if (bytes == null or count == 0 or count > max_chunk) {
        notify(context, win.WSAEINVAL, null, 0);
        return;
    }
    operation.init(socket, .write, context, count);
    operation.notification = .{ .io = notify };
    @memcpy(operation.storage, bytes.?[0..count]);
    operation.submit();
}

// Only after a final rejection was written. Never wait for the rest of an upload.
// A bounded nonblocking drain avoids abortive close with queued request bytes.
export fn wpk_win_finish_rejection(socket: *Socket) void {
    win.AcquireSRWLockExclusive(&socket.lock);
    defer win.ReleaseSRWLockExclusive(&socket.lock);
    if (socket.handle == win.INVALID_SOCKET or socket.pending.contains(.read)) return;
    _ = win.shutdown(socket.handle, win.SD_SEND);
    var enabled: win.u_long = 1;
    if (win.ioctlsocket(socket.handle, win.WPK_FIONBIO, &enabled) != 0) return;
    var buffer: [4096]u8 = undefined;
    for (0..16) |_| {
        if (win.recv(socket.handle, &buffer, buffer.len, 0) <= 0) break;
    }
}

export fn wpk_win_socket_close(socket: *Socket) void {
    socket.close();
}

export fn wpk_win_socket_claim_writer(socket: *Socket) u32 {
    win.AcquireSRWLockExclusive(&socket.lock);
    defer win.ReleaseSRWLockExclusive(&socket.lock);
    if (socket.handle == win.INVALID_SOCKET) return win.ERROR_OPERATION_ABORTED;
    if (socket.writer_claimed) return win.WSAEINPROGRESS;
    socket.writer_claimed = true;
    return 0;
}

export fn wpk_win_socket_release_writer(socket: *Socket) void {
    win.AcquireSRWLockExclusive(&socket.lock);
    defer win.ReleaseSRWLockExclusive(&socket.lock);
    socket.writer_claimed = false;
}

test "the listener handle cannot be inherited by subprocesses" {
    var bound: u16 = 0;
    var failure: u32 = 0;
    var storage: Socket = undefined;
    const socket = wpk_win_listen(&storage, "127.0.0.1", 0, &bound, &failure) orelse {
        try std.testing.expectEqual(@as(u32, 0), failure);
        return error.ListenerUnavailable;
    };
    defer socket.close();
    var flags: win.DWORD = undefined;
    try std.testing.expect(win.GetHandleInformation(@ptrFromInt(socket.handle), &flags) != 0);
    try std.testing.expectEqual(@as(win.DWORD, 0), flags & win.HANDLE_FLAG_INHERIT);
}

export fn wpk_win_milliseconds() u64 {
    return win.GetTickCount64();
}

const Tick = extern struct {
    context: ?*anyopaque,
    notify: *const fn (?*anyopaque) callconv(.c) void,
};

fn deliverTick(_: win.PTP_CALLBACK_INSTANCE, context: win.PVOID, timer: win.PTP_TIMER) callconv(.winapi) void {
    const tick: *const Tick = @ptrCast(@alignCast(context.?));
    win.CloseThreadpoolTimer(timer);
    tick.notify(tick.context);
}

export fn wpk_win_schedule_tick(tick: *Tick) c_int {
    const timer = win.CreateThreadpoolTimer(deliverTick, tick, null) orelse return 0;
    // Relative FILETIME values are negative multiples of 100 ns.
    var due = win.FILETIME{
        .dwLowDateTime = @bitCast(@as(i32, -1_000_000)),
        .dwHighDateTime = 0xffffffff,
    };
    win.SetThreadpoolTimer(timer, &due, 0, 0);
    return 1;
}
