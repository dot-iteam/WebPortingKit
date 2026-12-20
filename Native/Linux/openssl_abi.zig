// Minimal OpenSSL 3 ABI declarations used by the native bridge.
// Runtime APIs belong to the linked system libraries.
// Extracted from SDK declarations with Zig 0.17; keep in sync with ABI validation.

pub const BIO = opaque {};

pub const EVP_PKEY = opaque {};

pub const X509 = opaque {};

pub const SSL = opaque {};

pub const SSL_CTX = opaque {};

pub const pem_password_cb = fn (buf: [*c]u8, size: c_int, rwflag: c_int, userdata: ?*anyopaque) callconv(.c) c_int;

pub const BIO_METHOD = opaque {};

pub extern fn BIO_ctrl_pending(b: ?*BIO) callconv(.c) usize;

pub extern fn BIO_new(@"type": ?*const BIO_METHOD) callconv(.c) ?*BIO;

pub extern fn BIO_free(a: ?*BIO) callconv(.c) c_int;

pub extern fn BIO_read(b: ?*BIO, data: ?*anyopaque, dlen: c_int) callconv(.c) c_int;

pub extern fn BIO_write(b: ?*BIO, data: ?*const anyopaque, dlen: c_int) callconv(.c) c_int;

pub extern fn BIO_ctrl(bp: ?*BIO, cmd: c_int, larg: c_long, parg: ?*anyopaque) callconv(.c) c_long;

pub extern fn BIO_s_mem() callconv(.c) ?*const BIO_METHOD;

pub extern fn BIO_new_mem_buf(buf: ?*const anyopaque, len: c_int) callconv(.c) ?*BIO;

pub extern fn EVP_PKEY_free(pkey: ?*EVP_PKEY) callconv(.c) void;

pub extern fn X509_free(a: ?*X509) callconv(.c) void;

pub extern fn PEM_read_bio_X509(out: ?*BIO, x: [*c]?*X509, cb: ?*const pem_password_cb, u: ?*anyopaque) callconv(.c) ?*X509;

pub extern fn PEM_read_bio_PrivateKey(out: ?*BIO, x: [*c]?*EVP_PKEY, cb: ?*const pem_password_cb, u: ?*anyopaque) callconv(.c) ?*EVP_PKEY;

pub const SSL_METHOD = opaque {};

pub extern fn SSL_CTX_set_options(ctx: ?*SSL_CTX, op: u64) callconv(.c) u64;

pub extern fn SSL_select_next_proto(out: [*c][*c]u8, outlen: [*c]u8, in: [*c]const u8, inlen: c_uint, client: [*c]const u8, client_len: c_uint) callconv(.c) c_int;

pub const SSL_CTX_alpn_select_cb_func = ?*const fn (ssl: ?*SSL, out: [*c][*c]const u8, outlen: [*c]u8, in: [*c]const u8, inlen: c_uint, arg: ?*anyopaque) callconv(.c) c_int;

pub extern fn SSL_CTX_set_alpn_select_cb(ctx: ?*SSL_CTX, cb: SSL_CTX_alpn_select_cb_func, arg: ?*anyopaque) callconv(.c) void;

pub extern fn SSL_get0_alpn_selected(ssl: ?*const SSL, data: [*c][*c]const u8, len: [*c]c_uint) callconv(.c) void;

pub extern fn SSL_CTX_new(meth: ?*const SSL_METHOD) callconv(.c) ?*SSL_CTX;

pub extern fn SSL_CTX_free(?*SSL_CTX) callconv(.c) void;

pub extern fn SSL_set_bio(s: ?*SSL, rbio: ?*BIO, wbio: ?*BIO) callconv(.c) void;

pub extern fn SSL_get_rbio(s: ?*const SSL) callconv(.c) ?*BIO;

pub extern fn SSL_get_wbio(s: ?*const SSL) callconv(.c) ?*BIO;

pub extern fn SSL_CTX_use_PrivateKey(ctx: ?*SSL_CTX, pkey: ?*EVP_PKEY) callconv(.c) c_int;

pub extern fn SSL_CTX_use_certificate(ctx: ?*SSL_CTX, x: ?*X509) callconv(.c) c_int;

pub extern fn SSL_CTX_check_private_key(ctx: ?*const SSL_CTX) callconv(.c) c_int;

pub extern fn SSL_new(ctx: ?*SSL_CTX) callconv(.c) ?*SSL;

pub extern fn SSL_free(ssl: ?*SSL) callconv(.c) void;

pub extern fn SSL_read_ex(ssl: ?*SSL, buf: ?*anyopaque, num: usize, readbytes: [*c]usize) callconv(.c) c_int;

pub extern fn SSL_write_ex(s: ?*SSL, buf: ?*const anyopaque, num: usize, written: [*c]usize) callconv(.c) c_int;

pub extern fn SSL_CTX_ctrl(ctx: ?*SSL_CTX, cmd: c_int, larg: c_long, parg: ?*anyopaque) callconv(.c) c_long;

pub extern fn SSL_get_error(s: ?*const SSL, ret_code: c_int) callconv(.c) c_int;

pub extern fn TLS_server_method() callconv(.c) ?*const SSL_METHOD;

pub extern fn SSL_do_handshake(s: ?*SSL) callconv(.c) c_int;

pub extern fn SSL_shutdown(s: ?*SSL) callconv(.c) c_int;

pub extern fn SSL_set_accept_state(s: ?*SSL) callconv(.c) void;

pub extern fn ERR_clear_error() callconv(.c) void;

// SSL_OP_NO_COMPRESSION (bit 17) and SSL_OP_NO_RENEGOTIATION (bit 30).
pub const WPK_TLS_OPTIONS: u64 = (1 << 17) | (1 << 30);

pub const BIO_C_SET_BUF_MEM_EOF_RETURN = @as(c_int, 130);

pub inline fn BIO_set_mem_eof_return(b: ?*BIO, value: c_long) c_long {
    return BIO_ctrl(b, BIO_C_SET_BUF_MEM_EOF_RETURN, value, null);
}

pub const TLS1_2_VERSION = @as(c_int, 0x0303);

pub const OPENSSL_NPN_NEGOTIATED = @as(c_int, 1);

pub const SSL_TLSEXT_ERR_OK = @as(c_int, 0);

pub const SSL_TLSEXT_ERR_ALERT_FATAL = @as(c_int, 2);

pub const SSL_ERROR_WANT_READ = @as(c_int, 2);

pub const SSL_ERROR_WANT_WRITE = @as(c_int, 3);

pub const SSL_ERROR_ZERO_RETURN = @as(c_int, 6);

pub const SSL_CTRL_CHAIN_CERT = @as(c_int, 89);

pub const SSL_CTRL_SET_MIN_PROTO_VERSION = @as(c_int, 123);

pub inline fn SSL_CTX_set_min_proto_version(ctx: ?*SSL_CTX, version: c_long) c_long {
    return SSL_CTX_ctrl(ctx, SSL_CTRL_SET_MIN_PROTO_VERSION, version, null);
}
