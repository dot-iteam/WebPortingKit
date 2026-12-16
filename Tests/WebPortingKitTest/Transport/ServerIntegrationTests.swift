import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import WebPortingKit

@Suite("HTTP server integration")
struct HTTPServerIntegrationTests {
    @Test("plain HTTP/1.1 server handles a real request")
    func plainHTTP1ServerHandlesRealRequest() async throws {
        let server = TestServer(NativeHTTPServerBackend(identity: .http, app: makeIntegrationApp()))
        let port = try await startServer(server)
        defer {
            Task { await server.value.stop() }
        }

        let response = try await request(url: URL(string: "http://127.0.0.1:\(port)/ping")!)

        #expect(response.statusCode == 200)
        #expect(response.body == "pong")
    }

    @Test("HTTPS HTTP/1.1 server handles a real TLS request")
    func httpsHTTP1ServerHandlesRealTLSRequest() async throws {
        let server = TestServer(
            NativeHTTPServerBackend(
                identity: .secure(try makeFixtureIdentityPair(), mode: .http1),
                app: makeIntegrationApp()
            )
        )
        let port = try await startServer(server)
        defer {
            Task { await server.value.stop() }
        }

        let response = try await request(
            url: URL(string: "https://127.0.0.1:\(port)/ping")!,
            acceptsSelfSignedCertificates: true,
            expectedHTTPVersion: "1.1"
        )

        #expect(response.statusCode == 200)
        #expect(response.body == "pong")
    }

    @Test("HTTPS HTTP/2 server handles a real TLS request")
    func httpsHTTP2ServerHandlesRealTLSRequest() async throws {
        let server = TestServer(
            NativeHTTPServerBackend(
                identity: .secure(try makeFixtureIdentityPair(), mode: .http2),
                app: makeIntegrationApp()
            )
        )
        let port = try await startServer(server)
        defer {
            Task { await server.value.stop() }
        }

        let response = try await request(
            url: URL(string: "https://127.0.0.1:\(port)/ping")!,
            acceptsSelfSignedCertificates: true,
            expectedHTTPVersion: "2"
        )

        #expect(response.statusCode == 200)
        #expect(response.body == "pong")
    }

    @Test("HTTPS negotiated server handles a real TLS request")
    func httpsNegotiatedServerHandlesRealTLSRequest() async throws {
        let server = TestServer(
            NativeHTTPServerBackend(
                identity: .secure(try makeFixtureIdentityPair(), mode: .negotiated1to2),
                app: makeIntegrationApp()
            )
        )
        let port = try await startServer(server)
        defer {
            Task { await server.value.stop() }
        }

        let response = try await request(
            url: URL(string: "https://127.0.0.1:\(port)/ping")!,
            acceptsSelfSignedCertificates: true,
            expectedHTTPVersion: "2"
        )

        #expect(response.statusCode == 200)
        #expect(response.body == "pong")
    }

    @Test("server can stop and start again")
    func serverCanStopAndStartAgain() async throws {
        let server = TestServer(NativeHTTPServerBackend(identity: .http, app: makeIntegrationApp()))
        let firstRun = try await launchServer(server)
        _ = try await request(url: URL(string: "http://127.0.0.1:\(firstRun.port)/ping")!)

        await server.value.stop()
        try await firstRun.task.value

        let secondRun = try await launchServer(server)
        defer {
            Task { await server.value.stop() }
        }

        let response = try await request(url: URL(string: "http://127.0.0.1:\(secondRun.port)/ping")!)

        #expect(response.statusCode == 200)
        #expect(response.body == "pong")
    }

    @Test("malformed form URL encoded POST can be rejected as bad request")
    func malformedFormURLEncodedPOSTCanBeRejectedAsBadRequest() async throws {
        let server = TestServer(NativeHTTPServerBackend(identity: .http, app: makeIntegrationApp()))
        let port = try await startServer(server)
        defer {
            Task { await server.value.stop() }
        }

        let response = try await request(
            url: URL(string: "http://127.0.0.1:\(port)/profile")!,
            method: "POST",
            body: "name=John%&q=test",
            contentType: "application/x-www-form-urlencoded"
        )

        #expect(response.statusCode == 400)
        #expect(response.body.isEmpty)
    }

    private struct ProfileForm: Decodable {
        let name: String
        let q: String
    }

    @Test("large uploads and streaming echo cross multiple reads and writes")
    func streamingEcho() async throws {
        var app = HTTPApplication()
        app.post { request in
            guard let stream = request.bodyStream else { return HTTPResponse(status: .badRequest) }
            return HTTPResponse(headers: ["content-type": "text/plain"], stream: stream)
        }
        let server = TestServer(NativeHTTPServerBackend(app: app))
        let port = try await startServer(server)
        let payload = String(repeating: "streaming-data-", count: 20_000)
        do {
            let result = try await request(url: #require(URL(string: "http://127.0.0.1:\(port)/")), method: "POST", body: payload)
            #expect(result.statusCode == 200)
            #expect(result.body == payload)
        } catch {
            await server.value.stop()
            throw error
        }
        await server.value.stop()
    }

    @Test("response producer streams many chunks without precollection")
    func streamedResponse() async throws {
        var app = HTTPApplication()
        app.get { _ in
            HTTPResponse(stream: try HTTPBodyStream.bytes(HTTPBody(string: String(repeating: "abc", count: 5000)), chunkSize: 317))
        }
        let server = TestServer(NativeHTTPServerBackend(app: app))
        let port = try await startServer(server)
        do {
            let result = try await request(url: #require(URL(string: "http://127.0.0.1:\(port)/")))
            #expect(result.statusCode == 200)
            #expect(result.body == String(repeating: "abc", count: 5000))
        } catch {
            await server.value.stop()
            throw error
        }
        await server.value.stop()
    }

    @Test("graceful shutdown lets an active response finish")
    func gracefulActiveResponse() async throws {
        let gate = ServerLifecycleFoundationTests.BindGate()
        var app = HTTPApplication()
        app.get { _ in
            await gate.wait()
            return HTTPResponse(body: HTTPBody(string: "finished"))
        }
        var limits = HTTPServerLimits()
        limits.shutdownGracePeriodSeconds = 2
        let server = TestServer(NativeHTTPServerBackend(app: app, limits: limits))
        let port = try await startServer(server)
        let url = try #require(URL(string: "http://127.0.0.1:\(port)/"))
        let response = Task { try await request(url: url) }
        for _ in 0..<200 {
            if await gate.entered { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(await gate.entered)
        let shutdown = Task { await server.value.stop() }
        for _ in 0..<200 {
            if await server.backend.isStopping { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        await gate.release()
        let received = try await response.value
        #expect(received.body == "finished")
        await shutdown.value
        #expect(await server.backend.boundPort == nil)
    }

    private func makeIntegrationApp() -> HTTPApplication<DefaultHTTPRoutingHandler> {
        var app = HTTPApplication()
        app.get("ping") { _ -> HTTPResponse in
            HTTPResponse(
                status: .ok,
                headers: HTTPHeaders([("content-type", "text/plain; charset=utf-8")]),
                body: HTTPBody(string: "pong")
            )
        }
        app.post("profile") { request -> HTTPResponse in
            guard let form = try await request.getForm(ProfileForm.self, upTo: 1024 * 1024) else {
                return HTTPResponse(status: .badRequest)
            }
            return HTTPResponse(
                status: .ok,
                headers: HTTPHeaders([("content-type", "text/plain; charset=utf-8")]),
                body: HTTPBody(string: form.name)
            )
        }
        return app
    }

    private func makeFixtureIdentityPair() throws -> SecureIdentityPair {
        let certificateURL = try #require(Bundle.module.url(forResource: "sample", withExtension: "pem"))
        let privateKeyURL = try #require(Bundle.module.url(forResource: "sample-key", withExtension: "pem"))

        return SecureIdentityPair.pair(
            privateKey: .url(privateKeyURL),
            certificate: .url(certificateURL)
        )
    }

    private func startServer(
        _ server: TestServer,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws -> Int {
        try await launchServer(server, sourceLocation: sourceLocation).port
    }

    private func launchServer(
        _ server: TestServer,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws -> (task: Task<Void, any Error>, port: Int) {
        let serverTask = Task {
            try await server.value.start(host: "127.0.0.1", port: 0)
        }

        for _ in 0..<100 {
            if let port = await server.backend.boundPort {
                return (serverTask, port)
            }
            try await Task.sleep(for: .milliseconds(10))
        }

        serverTask.cancel()
        Issue.record("Expected server to bind to an ephemeral port", sourceLocation: sourceLocation)
        throw IntegrationTestError.serverDidNotStart
    }

    private func request(
        url: URL,
        method: String = "GET",
        body: String? = nil,
        contentType: String? = nil,
        acceptsSelfSignedCertificates: Bool = false,
        expectedHTTPVersion: String? = nil
    ) async throws -> (statusCode: Int, body: String) {
        #if os(Linux) || os(Windows)
        if acceptsSelfSignedCertificates {
            try #require(method == "GET" && body == nil && contentType == nil)
            // FoundationNetworking does not provide Apple's server-trust challenge APIs.
            // curl supplies an independent TLS/ALPN client for these loopback fixtures.
            let response = try await loopbackTLSRequest(url: url)
            if let expectedHTTPVersion {
                #expect(response.httpVersion == expectedHTTPVersion)
            }
            return (response.statusCode, response.body)
        }
        let session = URLSession(configuration: .ephemeral)
        #else
        let session: URLSession
        if acceptsSelfSignedCertificates {
            session = URLSession(
                configuration: .ephemeral,
                delegate: SelfSignedCertificateDelegate(),
                delegateQueue: nil
            )
        } else {
            session = URLSession(configuration: .ephemeral)
        }
        #endif
        defer {
            session.invalidateAndCancel()
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        if let body {
            request.httpBody = Data(body.utf8)
        }
        if let contentType {
            request.setValue(contentType, forHTTPHeaderField: "content-type")
        }

        let (data, response) = try await session.data(for: request)
        let httpResponse = try #require(response as? HTTPURLResponse)
        return (
            statusCode: httpResponse.statusCode,
            body: String(decoding: data, as: UTF8.self)
        )
    }
}

enum IntegrationTestError: Error {
    case serverDidNotStart
}

final class TestServer: @unchecked Sendable {
    let value: HTTPServer<DefaultHTTPRoutingHandler>
    let backend: NativeHTTPServerBackend<DefaultHTTPRoutingHandler>

    init(_ backend: NativeHTTPServerBackend<DefaultHTTPRoutingHandler>) {
        self.backend = backend
        self.value = HTTPServer(transport: backend)
    }
}

#if canImport(Security)
final class SelfSignedCertificateDelegate: NSObject, URLSessionDelegate {
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let serverTrust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        completionHandler(.useCredential, URLCredential(trust: serverTrust))
    }
}

#endif

#if os(Linux) || os(Windows)
func loopbackTLSRequest(url: URL, upload: Data? = nil) async throws -> (statusCode: Int, body: String, httpVersion: String) {
    // Certificate verification is bypassed only for this self-signed loopback test fixture.
    guard url.scheme == "https", url.host == "127.0.0.1" else {
        throw LoopbackTLSClientError.invalidURL
    }
    return try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global().async {
            do {
                let process = Process()
                #if os(Windows)
                let systemRoot = ProcessInfo.processInfo.environment["SystemRoot"] ?? "C:/Windows"
                if let curl = ProcessInfo.processInfo.environment["WPK_TEST_CURL"] {
                    process.executableURL = URL(fileURLWithPath: curl)
                } else {
                    process.executableURL = URL(fileURLWithPath: systemRoot)
                        .appendingPathComponent("System32").appendingPathComponent("curl.exe")
                }
                #else
                process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
                #endif
                process.arguments = [
                    "--disable", "--silent", "--show-error", "--insecure", "--noproxy", "*",
                    "--http2", "--max-time", "10", "--write-out", "\n%{http_code}\n%{http_version}",
                    url.absoluteString
                ]
                let uploadURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                defer { if upload != nil { try? FileManager.default.removeItem(at: uploadURL) } }
                if let upload {
                    try upload.write(to: uploadURL)
                    process.arguments?.insert(contentsOf: ["--data-binary", "@" + uploadURL.path, "--header", "Expect:"], at: 0)
                }
                // A file avoids pipe backpressure and Foundation's nonthrowing pipe-read
                // trap when an emulated Linux read is interrupted by a signal.
                let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                defer { try? FileManager.default.removeItem(at: outputURL) }
                try Data().write(to: outputURL)
                let output = try FileHandle(forWritingTo: outputURL)
                defer { try? output.close() }
                process.standardOutput = output
                try process.run()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else {
                    throw LoopbackTLSClientError.failed(process.terminationStatus)
                }
                let data = try Data(contentsOf: outputURL)
                var fields = String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
                guard fields.count >= 3 else { throw LoopbackTLSClientError.invalidResponse }
                let version = fields.removeLast()
                guard let status = Int(fields.removeLast()) else { throw LoopbackTLSClientError.invalidResponse }
                continuation.resume(returning: (status, fields.joined(separator: "\n"), version))
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}

private enum LoopbackTLSClientError: Error {
    case invalidURL
    case failed(Int32)
    case invalidResponse
}
#endif
