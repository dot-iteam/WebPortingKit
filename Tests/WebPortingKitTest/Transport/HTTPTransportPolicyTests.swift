import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import WebPortingKit

private final class PolicyClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date
    init(_ value: Date) { self.value = value }
    func now() -> Date { lock.withLock { value } }
    func set(_ value: Date) { lock.withLock { self.value = value } }
}

private final class NoPolicyRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@Suite("Central HTTP and HTTPS policy", .timeLimit(.minutes(1)))
struct HTTPTransportPolicyTests {
    private func availability(_ clock: PolicyClock) -> HTTPSAvailability {
        let state = HTTPSAvailability(validity: .init(notBefore: Date(timeIntervalSince1970: 100),
                                                      notAfter: Date(timeIntervalSince1970: 200)), now: { clock.now() })
        state.setPort(8443)
        return state
    }

    @Test func redirectsPreserveTargetAndNeverTrustHost() throws {
        let clock = PolicyClock(Date(timeIntervalSince1970: 150))
        let state = availability(clock)
        let gate = HTTPTransportGate(policy: .init(), publicHost: "example.com", isTLS: false, availability: state)
        let head = HTTPRequestHead(method: .POST, uri: "//a/%2F?next=%2Fsecret&x=1", headers: ["host": "evil.example", "x-forwarded-proto": "https"])
        let response = try #require(gate.response(for: head))
        #expect(response.status == .temporaryRedirect)
        #expect(response.headers.first(name: "location") == "https://example.com:8443//a/%2F?next=%2Fsecret&x=1")
        #expect(response.headers.first(name: "cache-control") == "no-store")
        state.setPort(443)
        #expect(gate.response(for: head)?.headers.first(name: "location") == "https://example.com//a/%2F?next=%2Fsecret&x=1")
        clock.set(Date(timeIntervalSince1970: 200))
        #expect(gate.response(for: head)?.status == .serviceUnavailable)
    }

    @Test func policyPrecedenceAndCertificateTransition() throws {
        var policy = HTTPTransportPolicy()
        try policy.endpoint("/auth", includingSubpaths: true, policy: .httpsOnly)
        try policy.endpoint("/health", policy: .allowHTTP)
        try policy.endpoint("/public", policy: .allowHTTPWhenHTTPSUnavailable)
        try policy.endpoint("/auth/info", method: .GET, policy: .allowHTTP)
        let clock = PolicyClock(Date(timeIntervalSince1970: 150))
        let state = availability(clock)
        let plain = HTTPTransportGate(policy: policy, publicHost: "localhost", isTLS: false, availability: state)
        let secure = HTTPTransportGate(policy: policy, publicHost: "localhost", isTLS: true, availability: state)
        #expect(plain.response(for: .init(method: .GET, uri: "/AUTH/login"))?.status == .forbidden)
        #expect(plain.response(for: .init(method: .GET, uri: "/auth/info")) == nil)
        #expect(plain.response(for: .init(method: .POST, uri: "/auth/info"))?.status == .forbidden)
        #expect(plain.response(for: .init(method: .GET, uri: "/health")) == nil)
        #expect(plain.response(for: .init(method: .GET, uri: "/public"))?.status == .temporaryRedirect)
        #expect(secure.response(for: .init(method: .POST, uri: "/auth/login")) == nil)
        clock.set(Date(timeIntervalSince1970: 201))
        #expect(plain.response(for: .init(method: .GET, uri: "/public")) == nil)
        #expect(plain.response(for: .init(method: .POST, uri: "/auth/login"))?.status == .forbidden)
        #expect(secure.response(for: .init(method: .POST, uri: "/auth/login"))?.status == .serviceUnavailable)
        state.setPort(nil)
        #expect(plain.response(for: .init(method: .GET, uri: "/public")) == nil)
    }

    @Test func gateRunsBeforeMiddlewareAndRechecksAfterHandler() async throws {
        let clock = PolicyClock(Date(timeIntervalSince1970: 150))
        let state = availability(clock)
        let calls = BodyRecorder()
        var app = HTTPApplication()
        app.middleware { _ in await calls.record("middleware"); return .next }
        app.get("auth") { _ in
            clock.set(Date(timeIntervalSince1970: 201))
            return HTTPResponse(body: HTTPBody(string: "secret"))
        }
        let gate = HTTPTransportGate(policy: .init(defaultPolicy: .httpsOnly), publicHost: "localhost", isTLS: false, availability: state)
        var exchange = HTTPExchange(app: app, maximumBodySize: 100, transportGate: gate)
        let head = HTTPRequestHead(method: .GET, uri: "/auth")
        #expect(await exchange.respond(to: head, body: nil, trailers: nil)?.status == .forbidden)
        #expect(await calls.calls() == 0)
        exchange.transportGate = HTTPTransportGate(policy: gate.policy, publicHost: "localhost", isTLS: true, availability: state)
        let response = await exchange.respond(to: head, body: nil, trailers: nil)
        #expect(response?.status == .serviceUnavailable)
        #expect(response?.body == nil)
        #expect(await calls.calls() == 1)
    }

    @Test func redirectBeforeExpectAndBodyConsumption() async throws {
        let clock = PolicyClock(Date(timeIntervalSince1970: 150))
        var app = HTTPApplication()
        app.post("upload") { _ in Issue.record("Redirect must not execute endpoint"); return HTTPResponse() }
        let gate = HTTPTransportGate(policy: .init(), publicHost: "example.com", isTLS: false, availability: availability(clock))
        let wire = NativeWireConnection()
        wire.feed("POST /upload?q=1 HTTP/1.1\r\nHost: evil.example\r\nExpect: 100-continue\r\nContent-Length: 999999\r\n\r\n")
        await NativeHTTPConnection.serve(wire, exchange: HTTPExchange(app: app, maximumBodySize: 1, transportGate: gate), limits: .init())
        #expect(wire.text.hasPrefix("HTTP/1.1 307"))
        #expect(wire.text.contains("https://example.com:8443/upload?q=1"))
    }

    @Test func expiredHTTP2LiveEndpointCannotNegotiate() async throws {
        let clock = PolicyClock(Date(timeIntervalSince1970: 201))
        var app = HTTPApplication()
        app.connectionEndpoint("/live", method: .CONNECT) { _ in
            Issue.record("Expired TLS must not reach negotiation")
            return HTTPConnectionUpgrade(protocolName: "echo") { _ in Issue.record("Unexpected handoff") }
        }
        let gate = HTTPTransportGate(policy: .init(), publicHost: "localhost", isTLS: true, availability: availability(clock))
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: app, maximumBodySize: 100, transportGate: gate), limits: .init())
        let fields: HTTPHeaders = [":method": "CONNECT", ":scheme": "https", ":authority": "localhost", ":path": "/live", ":protocol": "echo"]
        try await connection.headers(.init(type: 1, flags: 5, stream: 1, payload: HPACKEncoder.encode(fields)))
        for _ in 0..<200 {
            if try decodeTestFrames(wire.bytes).contains(where: { $0.type == 0 && $0.flags & 1 != 0 }) { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        var decoder = HPACKDecoder(maximumHeaderBytes: 16384, maximumHeaderCount: 100)
        let headers = try #require(decodeTestFrames(wire.bytes).first { $0.type == 1 })
        #expect(try decoder.decode(headers.payload).first(name: ":status") == "503")
        await connection.terminate()
    }

    @Test(arguments: ["evil.com:443", "user@example.com", "example.com/path", "example.com?x", "", "example.com\r\nInjected: yes"])
    func rejectsUntrustedRedirectAuthority(_ host: String) {
        #expect(throws: HTTPServerError.self) { try HTTPServerConfiguration(publicHost: host).validate() }
    }

    @Test func certificateDateParsingAndFixture() throws {
        func date(_ string: String, tag: UInt8 = 0x17) throws -> Date {
            try TLSCertificateValidity.date(.init(tag: tag, data: Data(string.utf8)))
        }
        #expect(try date("500101000000Z") == Date(timeIntervalSince1970: -631152000))
        #expect(try date("700101000000Z") == Date(timeIntervalSince1970: 0))
        #expect(try date("20500101000000Z", tag: 0x18) > date("491231235959Z"))
        for invalid in ["261301000000Z", "260230000000Z", "261101250000Z", "261101000000+0000", "2611010000Z"] {
            #expect(throws: HTTPServerError.self) { try date(invalid) }
        }
        let certificate = try #require(Bundle.module.url(forResource: "sample", withExtension: "pem"))
        let validity = try TLSCertificateValidity.load(Data(contentsOf: certificate))
        #expect(validity.notBefore < validity.notAfter)
        #expect(!validity.contains(validity.notAfter))
        #expect(validity.contains(validity.notBefore))
    }

    @Test func pairedListenersShareRoutesAndRestart() async throws {
        let certificate = try #require(Bundle.module.url(forResource: "sample", withExtension: "pem"))
        let key = try #require(Bundle.module.url(forResource: "sample-key", withExtension: "pem"))
        let dates = try TLSCertificateValidity.load(Data(contentsOf: certificate))
        let clock = PolicyClock(dates.notBefore.addingTimeInterval(1))
        var policy = HTTPTransportPolicy()
        try policy.endpoint("/auth", policy: .httpsOnly)
        try policy.endpoint("/public", policy: .allowHTTPWhenHTTPSUnavailable)
        var app = HTTPApplication()
        app.get("public") { _ in HTTPResponse(body: HTTPBody(string: "shared-app")) }
        app.get("auth") { _ in HTTPResponse(body: HTTPBody(string: "secure-app")) }
        let config = HTTPServerConfiguration(publicHost: "127.0.0.1", httpPort: 0, httpsPort: 0,
                                             tlsIdentity: .pair(privateKey: .url(key), certificate: .url(certificate)), transportPolicy: policy)
        let backend = HTTPConfiguredServerBackend(configuration: config, app: app, limits: .init(), now: { clock.now() })
        for _ in 0..<2 {
            clock.set(dates.notBefore.addingTimeInterval(1))
            let run = Task { try await backend.start(host: "127.0.0.1", port: 0) }
            for _ in 0..<400 {
                if await backend.httpBoundPort != nil, await backend.httpsBoundPort != nil { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            let httpPort = try #require(await backend.httpBoundPort)
            let httpsPort = try #require(await backend.httpsBoundPort)
            let session = URLSession(configuration: .ephemeral, delegate: NoPolicyRedirect(), delegateQueue: nil)
            let url = try #require(URL(string: "http://127.0.0.1:\(httpPort)/public"))
            let (_, redirect) = try await session.data(from: url)
            let response = try #require(redirect as? HTTPURLResponse)
            #expect(response.statusCode == 307)
            #expect(response.value(forHTTPHeaderField: "location") == "https://127.0.0.1:\(httpsPort)/public")
            let secureURL = try #require(URL(string: "https://127.0.0.1:\(httpsPort)/auth"))
            #if os(Linux) || os(Windows)
            let secure = try await loopbackTLSRequest(url: secureURL)
            #expect(secure.statusCode == 200)
            #expect(secure.body == "secure-app")
            #else
            let tls = URLSession(configuration: .ephemeral, delegate: SelfSignedCertificateDelegate(), delegateQueue: nil)
            let (data, secure) = try await tls.data(from: secureURL)
            #expect((secure as? HTTPURLResponse)?.statusCode == 200)
            #expect(String(decoding: data, as: UTF8.self) == "secure-app")
            tls.invalidateAndCancel()
            #endif
            clock.set(dates.notAfter.addingTimeInterval(1))
            let (plain, allowed) = try await session.data(from: url)
            #expect((allowed as? HTTPURLResponse)?.statusCode == 200)
            #expect(String(decoding: plain, as: UTF8.self) == "shared-app")
            let auth = try #require(URL(string: "http://127.0.0.1:\(httpPort)/auth"))
            let (_, blocked) = try await session.data(from: auth)
            #expect((blocked as? HTTPURLResponse)?.statusCode == 403)
            session.invalidateAndCancel()
            await backend.stop()
            try await run.value
            #expect(await backend.httpBoundPort == nil)
            #expect(await backend.httpsBoundPort == nil)
        }
    }

    @Test func missingTLSOnlyPermitsExplicitHTTPPolicy() async throws {
        var policy = HTTPTransportPolicy()
        try policy.endpoint("/public", policy: .allowHTTPWhenHTTPSUnavailable)
        let state = HTTPSAvailability(validity: nil)
        let gate = HTTPTransportGate(policy: policy, publicHost: "localhost", isTLS: false, availability: state)
        #expect(gate.response(for: .init(method: .GET, uri: "/public")) == nil)
        #expect(gate.response(for: .init(method: .GET, uri: "/private"))?.status == .serviceUnavailable)
        #expect(throws: HTTPServerError.self) {
            try HTTPServerConfiguration(publicHost: "localhost", httpPort: nil).validate()
        }
    }
    @Test(arguments: [HTTPSProtocolMode.http1, .http2])
    func expiryCancelsActiveTLSHandler(_ mode: HTTPSProtocolMode) async throws {
        let certificate = try #require(Bundle.module.url(forResource: "sample", withExtension: "pem"))
        let key = try #require(Bundle.module.url(forResource: "sample-key", withExtension: "pem"))
        let dates = try TLSCertificateValidity.load(Data(contentsOf: certificate))
        let clock = PolicyClock(dates.notBefore.addingTimeInterval(1))
        let calls = BodyRecorder()
        var app = HTTPApplication()
        app.get("slow") { _ in
            await calls.record("started")
            do { try await Task.sleep(for: .seconds(30)) }
            catch { await calls.record("cancelled"); throw error }
            Issue.record("Expired TLS request must be cancelled")
            return HTTPResponse(body: HTTPBody(string: "secret"))
        }
        let config = HTTPServerConfiguration(publicHost: "127.0.0.1", httpPort: 0, httpsPort: 0,
            tlsIdentity: .pair(privateKey: .url(key), certificate: .url(certificate)), httpsMode: mode)
        let backend = HTTPConfiguredServerBackend(configuration: config, app: app, limits: .init(), now: { clock.now() })
        let run = Task { try await backend.start(host: "127.0.0.1", port: 0) }
        defer { Task { await backend.stop() } }
        for _ in 0..<400 {
            if await backend.httpsBoundPort != nil { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        let port = try #require(await backend.httpsBoundPort)
        let url = try #require(URL(string: "https://127.0.0.1:\(port)/slow"))
        let request = Task {
            do {
                #if os(Linux) || os(Windows)
                let result = try await loopbackTLSRequest(url: url)
                #expect(result.statusCode != 200)
                #else
                let session = URLSession(configuration: .ephemeral, delegate: SelfSignedCertificateDelegate(), delegateQueue: nil)
                defer { session.invalidateAndCancel() }
                let (_, response) = try await session.data(from: url)
                #expect((response as? HTTPURLResponse)?.statusCode != 200)
                #endif
            } catch { /* Closing the expired TLS session is expected. */ }
        }
        for _ in 0..<400 {
            if await calls.calls() > 0 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await calls.body() == "started")
        clock.set(dates.notAfter.addingTimeInterval(1))
        await request.value
        for _ in 0..<400 {
            if await calls.calls() == 2 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await calls.body() == "cancelled")
        await backend.stop()
        try await run.value
    }

    @Test func noTLSListenerServesAllowedHTTPAndCancellationCleansUp() async throws {
        var app = HTTPApplication()
        app.get("health") { _ in HTTPResponse(body: HTTPBody(string: "healthy")) }
        var policy = HTTPTransportPolicy()
        try policy.endpoint("/health", policy: .allowHTTPWhenHTTPSUnavailable)
        let backend = HTTPConfiguredServerBackend(configuration: .init(publicHost: "localhost", httpPort: 0, transportPolicy: policy),
                                                 app: app, limits: .init())
        let run = Task { try await backend.start(host: "127.0.0.1", port: 0) }
        for _ in 0..<400 {
            if await backend.httpBoundPort != nil { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        let port = try #require(await backend.httpBoundPort)
        #expect(await backend.httpsBoundPort == nil)
        let session = URLSession(configuration: .ephemeral)
        let url = try #require(URL(string: "http://127.0.0.1:\(port)/health"))
        let (data, response) = try await session.data(from: url)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(String(decoding: data, as: UTF8.self) == "healthy")
        session.invalidateAndCancel()
        run.cancel()
        await #expect(throws: CancellationError.self) { try await run.value }
        #expect(await backend.httpBoundPort == nil)
        await backend.stop()
    }

    @Test func failedTLSBindRollsBackHTTPListener() async throws {
        let certificate = try #require(Bundle.module.url(forResource: "sample", withExtension: "pem"))
        let key = try #require(Bundle.module.url(forResource: "sample-key", withExtension: "pem"))
        let occupied = NativeHTTPServerBackend(app: HTTPApplication())
        let occupiedRun = Task { try await occupied.start(host: "127.0.0.1", port: 0) }
        for _ in 0..<400 {
            if await occupied.boundPort != nil { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        let port = try #require(await occupied.boundPort)
        let configuration = HTTPServerConfiguration(publicHost: "localhost", httpPort: 0, httpsPort: port,
            tlsIdentity: .pair(privateKey: .url(key), certificate: .url(certificate)))
        let backend = HTTPConfiguredServerBackend(configuration: configuration, app: HTTPApplication(), limits: .init())
        await #expect(throws: (any Error).self) { try await backend.start(host: "127.0.0.1", port: 0) }
        #expect(await backend.httpBoundPort == nil)
        #expect(await backend.httpsBoundPort == nil)
        await backend.stop()
        await occupied.stop()
        try await occupiedRun.value
    }

    @Test func strictHTTP1LiveEndpointRejectsBeforeHandshake() async {
        var app = HTTPApplication()
        app.connectionEndpoint("/live") { _ in
            Issue.record("Plaintext must not reach a strict live endpoint")
            return HTTPConnectionUpgrade(protocolName: "echo") { _ in Issue.record("Unexpected handoff") }
        }
        let state = HTTPSAvailability(validity: nil)
        let gate = HTTPTransportGate(policy: .init(defaultPolicy: .httpsOnly), publicHost: "localhost", isTLS: false, availability: state)
        let wire = NativeWireConnection()
        wire.feed("GET /live HTTP/1.1\r\nHost: localhost\r\nConnection: Upgrade\r\nUpgrade: echo\r\n\r\n")
        await NativeHTTPConnection.serve(wire, exchange: HTTPExchange(app: app, maximumBodySize: 100, transportGate: gate), limits: .init())
        #expect(wire.text.hasPrefix("HTTP/1.1 403"))
        #expect(!wire.text.contains("101 Switching Protocols"))
    }

}
