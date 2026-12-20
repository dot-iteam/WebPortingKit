#if os(Linux)
import Foundation
import Testing
@testable import WebPortingKit

@Suite("System OpenSSL transport")
struct OpenSSLTransportTests {
    @Test(arguments: [HTTPSProtocolMode.http1, .http2, .negotiated1to2]) func nativeTLSProtocols(_ mode: HTTPSProtocolMode) async throws {
        let certificate = try #require(Bundle.module.url(forResource: "sample", withExtension: "pem"))
        let key = try #require(Bundle.module.url(forResource: "sample-key", withExtension: "pem"))
        var app = HTTPApplication()
        app.get { _ in HTTPResponse(body: HTTPBody(string: "system-openssl")) }
        app.post { request -> HTTPResponse in
            HTTPResponse(stream: try #require(request.bodyStream))
        }
        let backend = NativeHTTPServerBackend(identity: .secure(.pair(privateKey: .url(key), certificate: .url(certificate)), mode: mode),
                                              app: app, limits: .init())
        let server = Task { try await backend.start(host: "127.0.0.1", port: 0) }
        do {
            var bound: Int?
            for _ in 0..<200 {
                bound = await backend.boundPort
                if bound != nil { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            let port = try #require(bound)
            let response = try await loopbackTLSRequest(url: #require(URL(string: "https://127.0.0.1:\(port)/")))
            #expect(response.statusCode == 200)
            #expect(response.body == "system-openssl")
            #expect(response.httpVersion == (mode == .http1 ? "1.1" : "2"))
            let upload = Data(repeating: 97, count: 256 * 1024 + 13)
            let echoed = try await loopbackTLSRequest(url: #require(URL(string: "https://127.0.0.1:\(port)/")), upload: upload)
            #expect(echoed.statusCode == 200)
            #expect(Data(echoed.body.utf8) == upload)
            #expect(echoed.httpVersion == (mode == .http1 ? "1.1" : "2"))
            await backend.stop()
            try await server.value
        } catch {
            server.cancel()
            await backend.stop()
            _ = await server.result
            throw error
        }
    }

    @Test func rejectsUnexpectedALPNAndHonorsNoALPNPolicy() throws {
        let certificate = try #require(Bundle.module.url(forResource: "sample", withExtension: "pem"))
        let key = try #require(Bundle.module.url(forResource: "sample-key", withExtension: "pem"))
        let identity = SecureIdentityPair.pair(privateKey: .url(key), certificate: .url(certificate))
        for mode in [HTTPSProtocolMode.http1, .http2, .negotiated1to2] {
            let context = try OpenSSLContext(identity: identity, mode: mode)
            for selection: Int32 in [-1, 3, .max] {
                #expect(throws: NativeTransportError.self) { try context.negotiatedVersion(selection) }
            }
            if mode == .http2 {
                #expect(throws: NativeTransportError.self) { try context.negotiatedVersion(0) }
                #expect(throws: NativeTransportError.self) { try context.negotiatedVersion(1) }
            } else {
                #expect(try context.negotiatedVersion(0) == .http1_1)
                #expect(try context.negotiatedVersion(1) == .http1_1)
            }
            if mode == .http1 {
                #expect(throws: NativeTransportError.self) { try context.negotiatedVersion(2) }
            } else {
                #expect(try context.negotiatedVersion(2) == .http2)
            }
        }
    }

    @Test func malformedIntermediateRejectsTheWholeChain() throws {
        let leaf = try #require(Bundle.module.url(forResource: "sample", withExtension: "pem"))
        let key = try #require(Bundle.module.url(forResource: "sample-key", withExtension: "pem"))
        var chain = try Data(contentsOf: leaf)
        chain.append(Data("\n-----BEGIN CERTIFICATE-----\nAQID\n-----END CERTIFICATE-----\n".utf8))
        #expect(throws: HTTPServerError.self) {
            try OpenSSLContext(identity: .pair(privateKey: .url(key), certificate: .data(chain)), mode: .http1)
        }
    }

    @Test func invalidIdentityRejected() {
        #expect(throws: HTTPServerError.self) {
            try OpenSSLContext(identity: .pair(privateKey: .data(Data()), certificate: .data(Data())), mode: .http1)
        }
    }
}
#endif
