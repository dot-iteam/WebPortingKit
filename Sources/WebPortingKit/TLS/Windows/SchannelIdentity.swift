#if os(Windows) && !hasFeature(Embedded)
import CWPKWindows
import Foundation

struct SchannelError: Error, Sendable {
    let status: Int32
    init(_ status: Int32) { self.status = status }
}

/// Holds the temporary certificate store and credential for all sessions on one listener.
final class SchannelIdentity: @unchecked Sendable {
    private let storage: WindowsStorage
    let credential: OpaquePointer
    let mode: Int32

    init(identity: SecureIdentityPair, mode: HTTPSProtocolMode) throws {
        let key: Data
        let certificates: [PEMDocument.Block]
        switch identity {
        case .pair(let privateKey, let certificateChain):
            let keys = try PEMDocument(privateKey.loadPEM()).blocks
            guard keys.count == 1, let block = keys.first else { throw HTTPServerError.invalidConfiguration }
            key = try Self.pkcs8(block)
            certificates = try PEMDocument(certificateChain.loadPEM()).blocks
        }
        switch mode {
        case .http1: self.mode = 0
        case .http2: self.mode = 1
        case .negotiated1to2: self.mode = 2
        }
        guard let keySize = UInt32(exactly: key.count) else { throw HTTPServerError.invalidConfiguration }
        var status: Int32 = 0
        let storage = WindowsStorage(wpk_win_identity_size())
        guard let handle = key.withUnsafeBytes({
            wpk_win_tls_identity_create(storage.pointer, $0.bindMemory(to: UInt8.self).baseAddress, keySize, &status)
        }) else {
            throw SchannelError(status)
        }
        do {
            for certificate in certificates {
                guard certificate.label == "CERTIFICATE", let size = UInt32(exactly: certificate.data.count) else {
                    throw HTTPServerError.invalidConfiguration
                }
                status = certificate.data.withUnsafeBytes {
                    wpk_win_tls_add_certificate(handle, $0.bindMemory(to: UInt8.self).baseAddress, size)
                }
                guard status == 0 else { throw SchannelError(status) }
            }
            status = wpk_win_tls_acquire(handle)
            guard status == 0 else { throw SchannelError(status) }
        } catch {
            wpk_win_tls_identity_free(handle)
            throw error
        }
        self.storage = storage
        credential = handle
    }

    deinit { wpk_win_tls_identity_free(credential) }

    private static func pkcs8(_ key: PEMDocument.Block) throws -> Data {
        let algorithm: [UInt8]
        switch key.label {
        case "PRIVATE KEY": return key.data
        case "RSA PRIVATE KEY":
            algorithm = [0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0]
        case "EC PRIVATE KEY":
            let fields = try DERFields.sequence(key.data)
            guard let parameters = fields.first(where: { $0.tag == 0xa0 }) else {
                throw HTTPServerError.invalidConfiguration
            }
            let curve = try DERFields.contents(parameters.data)
            guard curve.count == 1, curve[0].tag == 0x06 else { throw HTTPServerError.invalidConfiguration }
            algorithm = [0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01] + parameters.data
        default: throw HTTPServerError.invalidConfiguration
        }
        return der(tag: 0x30, bytes: Data([0x02, 0x01, 0x00]) + der(tag: 0x30, bytes: Data(algorithm))
                   + der(tag: 0x04, bytes: key.data))
    }

    private static func der(tag: UInt8, bytes: Data) -> Data {
        var length = bytes.count
        if length < 128 { return Data([tag, UInt8(length)]) + bytes }
        var encoded: [UInt8] = []
        while length > 0 {
            encoded.append(UInt8(truncatingIfNeeded: length))
            length >>= 8
        }
        return Data([tag, 0x80 | UInt8(encoded.count)]) + Data(encoded.reversed()) + bytes
    }
}
#endif
