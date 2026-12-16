#if !hasFeature(Embedded)
#if canImport(Security) && canImport(Network)
import Foundation
import Security
import Network

/// Imports keys in memory. Server startup never writes identities to a user's keychain.
func makeAppleTLSOptions(identity: SecureIdentityPair, mode: HTTPSProtocolMode) throws -> NWProtocolTLS.Options {
    let privatePEM: Data
    let certificatePEM: Data
    switch identity {
    case .pair(let key, let certificates):
        privatePEM = try key.loadPEM()
        certificatePEM = try certificates.loadPEM()
    }
    let certificateBlocks = try PEMDocument(certificatePEM).blocks
    let certificates = try certificateBlocks.map { block -> SecCertificate in
        guard block.label == "CERTIFICATE", let certificate = SecCertificateCreateWithData(nil, block.data as CFData) else {
            throw HTTPServerError.invalidConfiguration
        }
        return certificate
    }
    guard let leaf = certificates.first, let publicKey = SecCertificateCopyKey(leaf),
          let attributes = SecKeyCopyAttributes(publicKey) as? [String: Any],
          let keyType = attributes[kSecAttrKeyType as String] else { throw HTTPServerError.invalidConfiguration }
    let keys = try PEMDocument(privatePEM).blocks
    guard keys.count == 1, let block = keys.first,
          ["PRIVATE KEY", "RSA PRIVATE KEY", "EC PRIVATE KEY"].contains(block.label) else {
        throw HTTPServerError.invalidConfiguration
    }
    var bytes = block.data
    if block.label == "PRIVATE KEY" {
        let fields = try DERFields.sequence(bytes)
        guard fields.count >= 3, fields[2].tag == 4 else { throw HTTPServerError.invalidConfiguration }
        bytes = fields[2].data
    }
    if keyType as? String == kSecAttrKeyTypeECSECPrimeRandom as String {
        let fields = try DERFields.sequence(bytes)
        guard fields.count >= 2, fields[1].tag == 4,
              let publicBytes = SecKeyCopyExternalRepresentation(publicKey, nil) as Data? else {
            throw HTTPServerError.invalidConfiguration
        }
        bytes = publicBytes + fields[1].data
    }
    let keyAttributes: [String: Any] = [kSecAttrKeyType as String: keyType,
                                      kSecAttrKeyClass as String: kSecAttrKeyClassPrivate]
    guard let key = SecKeyCreateWithData(bytes as CFData, keyAttributes as CFDictionary, nil),
          let identity = SecIdentityCreate(nil, leaf, key),
          let protocolIdentity = sec_identity_create_with_certificates(identity, certificates as CFArray) else {
        throw HTTPServerError.invalidConfiguration
    }
    let options = NWProtocolTLS.Options()
    sec_protocol_options_set_local_identity(options.securityProtocolOptions, protocolIdentity)
    sec_protocol_options_set_min_tls_protocol_version(options.securityProtocolOptions, .TLSv12)
    let protocols: [String]
    switch mode {
    case .http1: protocols = ["http/1.1"]
    case .http2: protocols = ["h2"]
    case .negotiated1to2: protocols = ["h2", "http/1.1"]
    }
    for name in protocols { sec_protocol_options_add_tls_application_protocol(options.securityProtocolOptions, name) }
    return options
}
#endif
#endif
