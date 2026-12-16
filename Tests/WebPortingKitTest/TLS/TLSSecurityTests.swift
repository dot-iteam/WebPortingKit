import Foundation
import Testing
@testable import WebPortingKit

@Suite("TLS security configuration")
struct TLSSecurityTests {
    @Test("OS TLS accepts each supported ALPN configuration", arguments: [HTTPSProtocolMode.http1, .http2, .negotiated1to2])
    func nativeTLSConfiguration(_ mode: HTTPSProtocolMode) throws {
        try validateNativeTLS(identity: makeFixtureIdentityPair(), mode: mode)
    }

    @Test("plain HTTP constructs an OS listener without a TLS identity")
    func plainHTTPListener() throws {
        let listener = try makeNativeListener()
        listener.close()
    }

    @Test("secure server identity explicitly supports HTTP/1.1 only mode")
    func secureServerIdentityExplicitlySupportsHTTP1OnlyMode() throws {
        let identity = HTTPServerIdentity.secure(
            try makeFixtureIdentityPair(),
            mode: .http1
        )

        guard case .secure(_, let mode) = identity else {
            Issue.record("Expected secure identity")
            return
        }
        #expect(mode == .http1)
    }

    @Test("secure server identity explicitly supports HTTP/2 only mode")
    func secureServerIdentityExplicitlySupportsHTTP2OnlyMode() throws {
        let identity = HTTPServerIdentity.secure(
            try makeFixtureIdentityPair(),
            mode: .http2
        )

        guard case .secure(_, let mode) = identity else {
            Issue.record("Expected secure identity")
            return
        }
        #expect(mode == .http2)
    }

    @Test("secure server identity explicitly supports negotiated mode")
    func secureServerIdentityExplicitlySupportsNegotiatedMode() throws {
        let identity = HTTPServerIdentity.secure(
            try makeFixtureIdentityPair(),
            mode: .negotiated1to2
        )

        guard case .secure(_, let mode) = identity else {
            Issue.record("Expected secure identity")
            return
        }
        #expect(mode == .negotiated1to2)
    }

    @Test("certificate chain loads every PEM block, not just the leaf")
    func certificateChainLoadsEveryPEMBlock() throws {
        let certificateURL = try #require(Bundle.module.url(forResource: "sample", withExtension: "pem"))
        let singlePEM = try Data(contentsOf: certificateURL)

        // Sanity: a single-certificate PEM yields exactly one chain entry.
        #expect(try PEMDocument(singlePEM).blocks.count == 1)
        #expect(try PEMDocument(Data(contentsOf: certificateURL)).blocks.count == 1)

        // A multi-block PEM (leaf + intermediate, simulated by concatenation) must
        // load every certificate — the previous `.first`/single-cert code dropped all
        // but the leaf, breaking chain delivery.
        var fullChainPEM = singlePEM
        fullChainPEM.append(0x0A)
        fullChainPEM.append(singlePEM)
        #expect(try PEMDocument(fullChainPEM).blocks.count == 2)
    }

    private func makeFixtureIdentityPair() throws -> SecureIdentityPair {
        let certificateURL = try #require(Bundle.module.url(forResource: "sample", withExtension: "pem"))
        let privateKeyURL = try #require(Bundle.module.url(forResource: "sample-key", withExtension: "pem"))

        return SecureIdentityPair.pair(
            privateKey: .url(privateKeyURL),
            certificate: .url(certificateURL)
        )
    }
}

/// Exercise the actual platform TLS identity importer rather than a test-only parser.
func validateNativeTLS(identity: SecureIdentityPair, mode: HTTPSProtocolMode) throws {
    #if os(Linux)
    _ = try OpenSSLContext(identity: identity, mode: mode)
    #elseif os(Windows)
    _ = try SchannelIdentity(identity: identity, mode: mode)
    #elseif canImport(Network) && canImport(Security)
    _ = try makeAppleTLSOptions(identity: identity, mode: mode)
    #else
    throw NativeTransportError.unsupportedPlatform
    #endif
}
