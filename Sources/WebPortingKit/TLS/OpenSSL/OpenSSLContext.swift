#if !hasFeature(Embedded)
#if os(Linux)
import Foundation
internal import CWPKOpenSSL

/// Immutable after initialization. OpenSSL sessions retain their context owner.
final class OpenSSLContext: @unchecked Sendable {
    let handle: OpaquePointer
    private let mode: HTTPSProtocolMode

    init(identity: SecureIdentityPair, mode: HTTPSProtocolMode) throws {
        let key: Data
        let certificates: Data
        switch identity {
        case .pair(let privateKey, let certificate):
            key = try privateKey.loadPEM()
            certificates = try certificate.loadPEM()
        }
        let keyBlocks = try PEMDocument(key).blocks
        let certificateBlocks = try PEMDocument(certificates).blocks
        guard keyBlocks.count == 1,
              ["PRIVATE KEY", "RSA PRIVATE KEY", "EC PRIVATE KEY"].contains(keyBlocks[0].label),
              certificateBlocks.allSatisfy({ $0.label == "CERTIFICATE" }) else {
            throw HTTPServerError.invalidConfiguration
        }
        let protocolMode: Int32
        switch mode {
        case .http1: protocolMode = 0
        case .http2: protocolMode = 1
        case .negotiated1to2: protocolMode = 2
        }
        let context = key.withUnsafeBytes { keyBytes in
            certificates.withUnsafeBytes { certificateBytes in
                wpk_tls_context_create(keyBytes.bindMemory(to: UInt8.self).baseAddress, keyBytes.count,
                                       certificateBytes.bindMemory(to: UInt8.self).baseAddress, certificateBytes.count,
                                       certificateBlocks.count, protocolMode)
            }
        }
        guard let context else { throw HTTPServerError.invalidConfiguration }
        self.mode = mode
        handle = context
    }

    /// A client without ALPN can use HTTP/1.1 only when it is enabled.
    func negotiatedVersion(_ selection: Int32) throws -> HTTPVersion {
        switch selection {
        case 2 where mode != .http1: return .http2
        case 0...1 where mode != .http2: return .http1_1
        default: throw NativeTransportError.invalidReceive
        }
    }

    deinit { wpk_tls_context_free(handle) }
}
#endif
#endif
