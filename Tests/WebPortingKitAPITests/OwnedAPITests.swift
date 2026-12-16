import Foundation
import Testing
import WebPortingKit

// This target depends only on WebPortingKit: no NIO imports and no @testable access.
@Suite("Framework-owned public API")
struct OwnedAPITests {
    @Test func configuredServerRejectsAmbiguousStartAndInvalidConfiguration() async throws {
        var policy = HTTPTransportPolicy()
        try policy.endpoint("/auth", includingSubpaths: true, policy: .httpsOnly)
        let configured = HTTPServer(configuration: .init(publicHost: "localhost", httpPort: 0,
                                                         transportPolicy: policy), app: HTTPApplication())
        await #expect(throws: HTTPServerError.invalidConfiguration) {
            try await configured.start(host: "127.0.0.1", port: 8080)
        }
        let legacy = HTTPServer(app: HTTPApplication())
        await #expect(throws: HTTPServerError.invalidConfiguration) {
            try await legacy.start(host: "127.0.0.1")
        }
        let invalid = HTTPServer(configuration: .init(publicHost: "localhost", httpPort: nil),
                                 app: HTTPApplication())
        await #expect(throws: HTTPServerError.invalidConfiguration) {
            try await invalid.start(host: "127.0.0.1")
        }
        // Cancellation before binding must leave the configured server safe to stop.
        let start = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await configured.start(host: "127.0.0.1")
        }
        await #expect(throws: CancellationError.self) { try await start.value }
        await configured.stop()
        await invalid.stop()
    }

    @Test func endpointAPI() async throws {
        var app = HTTPApplication()
        app.endpoint("/health") { _ in HTTPResponse(status: .noContent) }
        let upgrade = HTTPConnectionUpgrade(protocolName: "echo") { stream in
            let size = min(stream.maximumReadChunkBytes, stream.maximumWriteChunkBytes)
            while let chunk = try await stream.read(maximumBytes: size) {
                try await stream.write(chunk)
            }
        }
        app.connectionEndpoint("/live") { _ in upgrade }
        app.endpoint("/combined", method: .GET) { request -> HTTPEndpointResult in
            request.headers.contains(name: "upgrade")
                ? .connection(upgrade) : .response(HTTPResponse(status: .noContent))
        }
        for path in ["/health", "/combined"] {
            let request = HTTPRequest(url: try #require(URL(string: path)), method: .GET)
            var context = HTTPContext(request: request)
            #expect(try await app.handler.routeWithDecision(context: &context) == .respond)
            #expect(context.response.status == .noContent)
        }
    }

    @Test func applicationWithoutNIO() async throws {
        var app = HTTPApplication()
        app.middleware { context in
            context.response.headers.add(name: "X-Middleware", value: "yes")
            return .next
        }
        app.post { request in
            HTTPResponse(status: .created, headers: ["X-Route": "yes"], body: request.body)
        }
        let request = HTTPRequest(url: try #require(URL(string: "/")), method: .POST,
                                  headers: ["Cookie": "session=abc"], body: HTTPBody(string: "payload"))
        var context = HTTPContext(request: request)
        #expect(try await app.handler.routeWithDecision(context: &context) == .respond)
        #expect(context.response.status == .created)
        #expect(context.response.headers.first(name: "x-middleware") == "yes")
        #expect(context.response.body?.data == Data("payload".utf8))
        #expect(request.cookies["session"] == "abc")
        let server = HTTPServer(app: app)
        await server.stop()
    }

    @Test func duplicateHeadersAndValueSemantics() {
        var headers = HTTPHeaders([("Set-Cookie", "a=1"), ("set-cookie", "b=2"), ("X-ID", "3")])
        let original = headers
        #expect(headers["SET-COOKIE"] == ["a=1", "b=2"])
        #expect(headers.first?.name == "Set-Cookie")
        headers.replaceOrAdd(name: "SET-cookie", value: "c=4")
        #expect(headers["set-cookie"] == ["c=4"])
        #expect(original["set-cookie"] == ["a=1", "b=2"])
        headers.remove(name: "x-ID")
        #expect(!headers.contains(name: "X-ID"))
        headers.add(contentsOf: original)
        #expect(headers["set-cookie"] == ["c=4", "a=1", "b=2"])
        #expect(HTTPHeaders([("Ä", "value")]).first(name: "ä") == nil)
    }

    @Test func bodyValueSemanticsAndBounds() {
        var body = HTTPBody(string: "hello")
        let original = body
        body.append(HTTPBody(bytes: [0, 255]))
        #expect(original.data == Data("hello".utf8))
        #expect(body.getBytes(at: 5, length: 2) == [0, 255])
        #expect(body.getString(at: 5, length: 2) == nil)
        #expect(body.getBytes(at: -1, length: 1) == nil)
        #expect(body.getBytes(at: 1, length: Int.max) == nil)
        #expect(body.getBytes(at: Int.max, length: 0) == nil)
        #expect(body.getBytes(at: 7, length: 0) == [])
        #expect(body.withUnsafeBytes { $0.count } == 7)
        let sliced = Data([0, 1, 2, 3]).dropFirst(2)
        #expect(HTTPBody(data: sliced).getBytes(at: 0, length: 2) == [2, 3])
    }

    @Test func customMetadataAndBodyLimitProtocol() {
        struct Limits: HTTPBodyLimitProviding {
            func maximumBodySize(for head: HTTPRequestHead) -> Int? {
                head.method == .init(rawValue: "UPLOAD") ? 10 : 0
            }
        }
        let head = HTTPRequestHead(method: .init(rawValue: "UPLOAD"), uri: "/file")
        #expect(Limits().maximumBodySize(for: head) == 10)
        #expect(HTTPMethod(rawValue: "get") != .GET)
        #expect(HTTPResponseStatus(statusCode: 299, reasonPhrase: "Custom").reasonPhrase == "Custom")
        #expect(HTTPResponseStatus(statusCode: 200, reasonPhrase: "Different") == .ok)
        #expect(HTTPResponseStatus(statusCode: -1).code == 0)
    }
}

extension OwnedAPITests {
    @Test func streamingPublicAPIWithoutNIO() async throws {
        struct Form: Decodable { let name: String }
        let stream = try HTTPBodyStream.bytes(HTTPBody(string: "name=Grace"), chunkSize: 2)
        let request = HTTPRequest(url: try #require(URL(string: "/")), method: .POST,
                                  headers: ["content-type": "application/x-www-form-urlencoded"], bodyStream: stream)
        let decoded = try await request.getForm(Form.self, upTo: 128)
        #expect(decoded?.name == "Grace")
        let response = HTTPResponse(stream: try HTTPBodyStream.bytes(HTTPBody(string: "ok")))
        #expect(try await response.collectBody(upTo: 2).data == Data("ok".utf8))
        var limits = HTTPServerLimits()
        limits.maximumRequestBodyBytes = 1024
        let server = HTTPServer(app: HTTPApplication(), limits: limits)
        await server.stop()
    }
}
