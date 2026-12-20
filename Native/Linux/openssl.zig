// SSL_CTX and SSL are the opaque handles. OpenSSL owns all cryptographic state.
// No wrapper objects or references to Swift's temporary buffers survive a call.
const std = @import("std");
const ssl = @import("openssl_abi.zig");
const Context = ssl.SSL_CTX;
const Session = ssl.SSL;

pub const panic = std.debug.FullPanic(failFast);
fn failFast(_: []const u8, _: ?usize) noreturn {
    @trap();
}

const protocols = [_][]const u8{ "\x08http/1.1", "\x02h2", "\x02h2\x08http/1.1" };

fn selectProtocol(_: ?*Session, out: [*c][*c]const u8, length: [*c]u8, input: [*c]const u8, count: c_uint, argument: ?*anyopaque) callconv(.c) c_int {
    const supported: *const []const u8 = @ptrCast(@alignCast(argument orelse return ssl.SSL_TLSEXT_ERR_ALERT_FATAL));
    if (input == null or count == 0) return ssl.SSL_TLSEXT_ERR_ALERT_FATAL;
    var selected: [*c]u8 = null;
    const result = ssl.SSL_select_next_proto(&selected, length, supported.ptr, @intCast(supported.len), input, count);
    if (result != ssl.OPENSSL_NPN_NEGOTIATED) return ssl.SSL_TLSEXT_ERR_ALERT_FATAL;
    out.* = selected;
    return ssl.SSL_TLSEXT_ERR_OK;
}

fn installKey(ctx: *Context, key: [*]const u8, size: c_int) bool {
    const bio = ssl.BIO_new_mem_buf(key, size) orelse return false;
    defer _ = ssl.BIO_free(bio);
    // Supplying an explicit empty password prevents interactive prompting.
    var password = [_]u8{0};
    const parsed = ssl.PEM_read_bio_PrivateKey(bio, null, null, &password) orelse return false;
    defer ssl.EVP_PKEY_free(parsed);
    return ssl.SSL_CTX_use_PrivateKey(ctx, parsed) == 1;
}

fn installChain(ctx: *Context, bytes: [*]const u8, size: c_int, count: usize) bool {
    const bio = ssl.BIO_new_mem_buf(bytes, size) orelse return false;
    defer _ = ssl.BIO_free(bio);
    // Swift counted the PEM blocks. A failed intermediate decode is fatal.
    for (0..count) |index| {
        const cert = ssl.PEM_read_bio_X509(bio, null, null, null) orelse return false;
        defer ssl.X509_free(cert);
        if (index == 0) {
            if (ssl.SSL_CTX_use_certificate(ctx, cert) != 1) return false;
        } else if (ssl.SSL_CTX_ctrl(ctx, ssl.SSL_CTRL_CHAIN_CERT, 1, cert) != 1) return false;
    }
    return true;
}

export fn wpk_tls_context_create(key: ?[*]const u8, key_size: usize, chain: ?[*]const u8, chain_size: usize, count: usize, mode: c_int) ?*Context {
    if (mode < 0 or mode >= protocols.len or count == 0 or count > chain_size) return null;
    if (key_size == 0 or key_size > std.math.maxInt(c_int) or chain_size > std.math.maxInt(c_int)) return null;
    ssl.ERR_clear_error();
    defer ssl.ERR_clear_error();
    const ctx = ssl.SSL_CTX_new(ssl.TLS_server_method()) orelse return null;
    var ready = false;
    defer if (!ready) ssl.SSL_CTX_free(ctx);
    if (ssl.SSL_CTX_set_min_proto_version(ctx, ssl.TLS1_2_VERSION) != 1) return null;
    _ = ssl.SSL_CTX_set_options(ctx, ssl.WPK_TLS_OPTIONS);
    if (!installKey(ctx, key orelse return null, @intCast(key_size))) return null;
    if (!installChain(ctx, chain orelse return null, @intCast(chain_size), count)) return null;
    if (ssl.SSL_CTX_check_private_key(ctx) != 1) return null;
    ssl.SSL_CTX_set_alpn_select_cb(ctx, selectProtocol, @ptrCast(@constCast(&protocols[@intCast(mode)])));
    ready = true;
    return ctx;
}

export fn wpk_tls_context_free(ctx: ?*Context) void {
    ssl.SSL_CTX_free(ctx);
}

export fn wpk_tls_session_create(context: ?*Context) ?*Session {
    const session = ssl.SSL_new(context orelse return null) orelse return null;
    var ready = false;
    defer if (!ready) ssl.SSL_free(session);
    const input = ssl.BIO_new(ssl.BIO_s_mem()) orelse return null;
    defer if (!ready) {
        _ = ssl.BIO_free(input);
    };
    if (ssl.BIO_set_mem_eof_return(input, -1) != 1) return null;
    const output = ssl.BIO_new(ssl.BIO_s_mem()) orelse return null;
    ssl.SSL_set_bio(session, input, output);
    ssl.SSL_set_accept_state(session);
    ready = true;
    return session;
}

export fn wpk_tls_session_free(session: ?*Session) void {
    ssl.SSL_free(session);
}

fn classify(session: *Session, result: c_int) c_int {
    if (result > 0) return 1;
    return switch (ssl.SSL_get_error(session, result)) {
        ssl.SSL_ERROR_ZERO_RETURN => 0,
        ssl.SSL_ERROR_WANT_READ => -2,
        ssl.SSL_ERROR_WANT_WRITE => -3,
        else => -1,
    };
}

export fn wpk_tls_handshake(session: *Session) c_int {
    ssl.ERR_clear_error();
    return classify(session, ssl.SSL_do_handshake(session));
}

export fn wpk_tls_read(session: *Session, bytes: [*]u8, size: usize, count: *usize) c_int {
    count.* = 0;
    if (size == 0 or size > 65536) return -1;
    ssl.ERR_clear_error();
    return classify(session, ssl.SSL_read_ex(session, bytes, size, count));
}

export fn wpk_tls_write(session: *Session, bytes: [*]const u8, size: usize, written: *usize) c_int {
    written.* = 0;
    if (size == 0 or size > 16384) return -1;
    ssl.ERR_clear_error();
    return classify(session, ssl.SSL_write_ex(session, bytes, size, written));
}

export fn wpk_tls_feed(session: *Session, bytes: [*]const u8, size: usize) c_int {
    if (size == 0 or size > 65536) return 0;
    const input = ssl.SSL_get_rbio(session);
    if (ssl.BIO_ctrl_pending(input) > 262144 - size) return 0;
    return @intFromBool(ssl.BIO_write(input, bytes, @intCast(size)) == size);
}

export fn wpk_tls_drain(session: *Session, bytes: [*]u8, size: usize) c_int {
    if (size == 0 or size > std.math.maxInt(c_int)) return -1;
    const output = ssl.SSL_get_wbio(session);
    if (ssl.BIO_ctrl_pending(output) == 0) return 0;
    return ssl.BIO_read(output, bytes, @intCast(size));
}

export fn wpk_tls_protocol(session: *Session) c_int {
    var bytes: [*c]const u8 = null;
    var length: c_uint = 0;
    ssl.SSL_get0_alpn_selected(session, &bytes, &length);
    if (length == 0) return 0;
    if (bytes == null) return -1;
    if (length == 2 and std.mem.eql(u8, bytes[0..2], "h2")) return 2;
    if (length == 8 and std.mem.eql(u8, bytes[0..8], "http/1.1")) return 1;
    return -1;
}

export fn wpk_tls_shutdown(session: *Session) c_int {
    ssl.ERR_clear_error();
    return ssl.SSL_shutdown(session);
}
