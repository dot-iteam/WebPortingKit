#if !hasFeature(Embedded)
#if os(Linux)
internal import CWPKOpenSSL

/// The owning actor serializes all access; this holder provides nonisolated destruction.
final class OpenSSLSession: @unchecked Sendable {
    let handle: OpaquePointer
    init(handle: OpaquePointer) { self.handle = handle }
    deinit { wpk_tls_session_free(handle) }
}
#endif
#endif
