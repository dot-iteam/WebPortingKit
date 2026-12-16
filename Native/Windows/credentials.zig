// CNG owns private-key operations and Crypt32 owns the certificate store.
// Swift retains the identity while any Schannel session could use its credential.
const std = @import("std");
const abi = @import("abi.zig");
const win = abi.win;

pub const panic = abi.panic;

const no_credentials = abi.hresult(0x8009030e);
const internal_error = abi.hresult(0x80090304);
const invalid_token = abi.hresult(0x80090308);
const unknown_credentials = abi.hresult(0x8009030d);

// These layouts also allow cross-checking the Windows implementation with the
// bundled MinGW headers, which do not declare the crypto-agile credential type.
const TLSParameters = extern struct {
    cAlpnIds: win.DWORD = 0,
    rgstrAlpnIds: ?*anyopaque = null,
    grbitDisabledProtocols: win.DWORD = 0,
    cDisabledCrypto: win.DWORD = 0,
    pDisabledCrypto: ?*anyopaque = null,
    dwFlags: win.DWORD = 0,
};

const SchCredentials = extern struct {
    dwVersion: win.DWORD = 5, // SCH_CREDENTIALS_VERSION
    dwCredFormat: win.DWORD = 0,
    cCreds: win.DWORD = 0,
    paCred: [*c]win.PCCERT_CONTEXT = null,
    hRootStore: win.HCERTSTORE = null,
    cMappers: win.DWORD = 0,
    aphMappers: ?*anyopaque = null,
    dwSessionLifespan: win.DWORD = 0,
    dwFlags: win.DWORD = 0,
    cTlsParameters: win.DWORD = 0,
    pTlsParameters: ?*TLSParameters = null,
};

comptime {
    if (@hasDecl(win, "SCH_CREDENTIALS")) {
        const platform = win.SCH_CREDENTIALS;
        if (@sizeOf(platform) != @sizeOf(SchCredentials) or
            @offsetOf(platform, "pTlsParameters") != @offsetOf(SchCredentials, "pTlsParameters"))
            @compileError("SCH_CREDENTIALS layout differs from the Windows SDK");
    }
    if (@hasDecl(win, "TLS_PARAMETERS")) {
        const platform = win.TLS_PARAMETERS;
        if (@sizeOf(platform) != @sizeOf(TLSParameters) or
            @offsetOf(platform, "grbitDisabledProtocols") != @offsetOf(TLSParameters, "grbitDisabledProtocols"))
            @compileError("TLS_PARAMETERS layout differs from the Windows SDK");
    }
}

pub const Identity = struct {
    provider: win.NCRYPT_PROV_HANDLE = 0,
    key: win.NCRYPT_KEY_HANDLE = 0,
    key_name: [37]u16 = @splat(0),
    store: win.HCERTSTORE = null,
    certificate: win.PCCERT_CONTEXT = null,
    credentials: win.CredHandle = undefined,
    acquired: bool = false,

    fn deinit(self: *Identity) void {
        if (self.acquired) _ = win.FreeCredentialsHandle(&self.credentials);
        if (self.certificate != null) _ = win.CertFreeCertificateContext(self.certificate);
        if (self.store != null) _ = win.CertCloseStore(self.store, 0);
        // Deleting the persisted key also frees its open handle on success.
        if (self.key != 0 and win.NCryptDeleteKey(self.key, win.NCRYPT_SILENT_FLAG) != 0)
            _ = win.NCryptFreeObject(self.key);
        if (self.provider != 0) _ = win.NCryptFreeObject(self.provider);
    }

    fn importKey(self: *Identity, key: [*]const u8, size: u32) i32 {
        var random: [16]u8 = undefined;
        if (win.BCryptGenRandom(null, &random, random.len, win.BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0)
            return internal_error;
        @memcpy(self.key_name[0..4], abi.wide("WPK-"));
        const digits = "0123456789abcdef";
        for (random, 0..) |byte, index| {
            self.key_name[4 + index * 2] = digits[byte >> 4];
            self.key_name[5 + index * 2] = digits[byte & 15];
        }
        var name = win.NCryptBuffer{
            .cbBuffer = @sizeOf(@TypeOf(self.key_name)),
            .BufferType = win.NCRYPTBUFFER_PKCS_KEY_NAME,
            .pvBuffer = &self.key_name,
        };
        var options = win.NCryptBufferDesc{ .ulVersion = win.NCRYPTBUFFER_VERSION, .cBuffers = 1, .pBuffers = &name };
        const opened = win.NCryptOpenStorageProvider(&self.provider, abi.wide("Microsoft Software Key Storage Provider").ptr, 0);
        if (opened != 0) return opened;
        return win.NCryptImportKey(self.provider, 0, abi.wide("PKCS8_PRIVATEKEY").ptr, &options, &self.key, @constCast(key), size, win.NCRYPT_SILENT_FLAG);
    }

    fn matchesCertificate(self: *Identity) bool {
        const info = &self.certificate.*.pCertInfo.*.SubjectPublicKeyInfo;
        const oid = std.mem.span(info.Algorithm.pszObjId orelse return false);
        const blob = if (std.mem.eql(u8, oid, "1.2.840.113549.1.1.1"))
            abi.wide("RSAPUBLICBLOB")
        else if (std.mem.eql(u8, oid, "1.2.840.10045.2.1"))
            abi.wide("ECCPUBLICBLOB")
        else
            return false;
        var public_key: win.BCRYPT_KEY_HANDLE = null;
        if (win.CryptImportPublicKeyInfoEx2(win.X509_ASN_ENCODING, info, 0, null, &public_key) == 0)
            return false;
        defer _ = win.BCryptDestroyKey(public_key);

        var private_size: win.DWORD = 0;
        var public_size: win.ULONG = 0;
        if (win.NCryptExportKey(self.key, 0, blob.ptr, null, null, 0, &private_size, 0) != 0 or
            win.BCryptExportKey(public_key, null, blob.ptr, null, 0, &public_size, 0) != 0 or
            private_size != public_size or public_size == 0) return false;

        var own: [8192]u8 = undefined;
        var certificate: [8192]u8 = undefined;
        if (private_size > own.len) return false;
        if (win.NCryptExportKey(self.key, 0, blob.ptr, null, &own, private_size, &private_size, 0) != 0 or
            win.BCryptExportKey(public_key, null, blob.ptr, &certificate, public_size, &public_size, 0) != 0 or
            private_size == 0 or private_size != public_size or private_size > own.len or public_size > certificate.len) return false;
        return std.mem.eql(u8, own[0..private_size], certificate[0..public_size]);
    }
};

export fn wpk_win_identity_size() usize {
    return @sizeOf(Identity);
}

export fn wpk_win_tls_identity_create(identity: *Identity, key: ?[*]const u8, size: u32, status: *i32) ?*Identity {
    status.* = invalid_token;
    if (size == 0 or size > 256 * 1024) return null;
    const input = key orelse return null;
    identity.* = .{};
    status.* = identity.importKey(input, size);
    if (status.* != 0) {
        identity.deinit();
        return null;
    }
    // CERT_STORE_PROV_MEMORY is integer resource identifier 2.
    identity.store = win.CertOpenStore(@ptrFromInt(2), 0, 0, win.CERT_STORE_CREATE_NEW_FLAG, null);
    if (identity.store == null) {
        status.* = abi.hresult(win.GetLastError());
        identity.deinit();
        return null;
    }
    return identity;
}

export fn wpk_win_tls_add_certificate(identity: *Identity, der: ?[*]const u8, size: u32) i32 {
    if (identity.acquired or size == 0 or size > 256 * 1024) return invalid_token;
    const bytes = der orelse return invalid_token;
    var certificate: win.PCCERT_CONTEXT = null;
    if (win.CertAddEncodedCertificateToStore(identity.store, win.X509_ASN_ENCODING, bytes, size, win.CERT_STORE_ADD_USE_EXISTING, &certificate) == 0) return abi.hresult(win.GetLastError());
    if (certificate == null) return internal_error;
    if (identity.certificate == null)
        identity.certificate = certificate
    else
        _ = win.CertFreeCertificateContext(certificate);
    return 0;
}

export fn wpk_win_tls_acquire(identity: *Identity) i32 {
    if (identity.acquired) return 0;
    if (identity.certificate == null) return no_credentials;
    if (!identity.matchesCertificate()) return unknown_credentials;
    var provider = std.mem.zeroes(win.CRYPT_KEY_PROV_INFO);
    provider.pwszContainerName = &identity.key_name;
    provider.pwszProvName = @constCast(abi.wide("Microsoft Software Key Storage Provider").ptr);
    if (win.CertSetCertificateContextProperty(identity.certificate, win.CERT_KEY_PROV_INFO_PROP_ID, 0, &provider) == 0)
        return abi.hresult(win.GetLastError());
    var parameters = TLSParameters{ .grbitDisabledProtocols = win.SP_PROT_SSL2_SERVER | win.SP_PROT_SSL3_SERVER |
        win.SP_PROT_TLS1_0_SERVER | win.SP_PROT_TLS1_1_SERVER };
    var options = SchCredentials{
        .cCreds = 1,
        .paCred = &identity.certificate,
        .dwFlags = win.SCH_USE_STRONG_CRYPTO,
        .cTlsParameters = 1,
        .pTlsParameters = &parameters,
    };
    const status = win.AcquireCredentialsHandleW(null, @constCast(abi.wide("Microsoft Unified Security Protocol Provider").ptr), win.SECPKG_CRED_INBOUND, null, &options, null, null, &identity.credentials, null);
    identity.acquired = status == 0;
    return status;
}

export fn wpk_win_tls_identity_free(identity: *Identity) void {
    identity.deinit();
}
