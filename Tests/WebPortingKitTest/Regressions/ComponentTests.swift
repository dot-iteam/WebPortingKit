import Foundation
import Testing
@testable import WebPortingKit

@Suite("Component boundaries")
struct ComponentTests {
    private func request(_ path: String = "/", body: HTTPBody? = nil) throws -> HTTPRequest {
        HTTPRequest(url: try #require(URL(string: path)), method: .GET, headers: [:], body: body, trailers: nil, cookies: [:])
    }

    @Test("body collection is independent of frame boundaries", arguments: [0, 1, 2, 7, 8])
    func accumulation(_ split: Int) async throws {
        let pipe = HTTPBodyPipe(byteLimit: 8, chunkLimit: 2, totalLimit: 8, demand: {})
        let bytes = Array("12345678".utf8)
        try pipe.offer(HTTPBody(bytes: bytes.prefix(split)))
        try pipe.offer(HTTPBody(bytes: bytes.dropFirst(split)))
        var collected = Data()
        while collected.count < 8 {
            collected.append(try #require(await pipe.read(upTo: 3)).data)
        }
        #expect(collected == Data(bytes))
        #expect(throws: HTTPBodyStreamError.limitExceeded) { try pipe.offer(HTTPBody(string: "9")) }
        pipe.finish()
        #expect(try await pipe.read(upTo: 1) == nil)
    }

    @Test("declared size rejects before body allocation")
    func declaredSize() throws {
        var limits = HTTP1RequestDecoder.Limits()
        limits.maximumBodyBytes = 8
        var decoder = try HTTP1RequestDecoder(limits: limits)
        var cursor = 0
        #expect(throws: HTTP1RequestDecoder.Failure.bodyTooLarge) {
            _ = try decoder.next(in: Data("POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 9\r\n\r\n".utf8), cursor: &cursor)
        }
    }

    @Test("unrepresentable content lengths fail without integer overflow")
    func accumulatorOverflow() throws {
        var decoder = try HTTP1RequestDecoder()
        var cursor = 0
        #expect(throws: (any Error).self) {
            _ = try decoder.next(in: Data("POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 999999999999999999999999999999\r\n\r\n".utf8), cursor: &cursor)
        }
    }

    @Test("MIME parsing preserves quoted values and normalizes names")
    func mimeQuotes() throws {
        let parsed = try #require(parseMIMEParameters(" FORM-DATA ; NAME=\"a;b\"; filename=\"a\\\"b.txt\""))
        #expect(parsed.type == "form-data")
        #expect(parsed.parameters["name"] == "a;b")
        #expect(parsed.parameters["filename"] == "a\"b.txt")
    }

    @Test("MIME parsing rejects malformed parameters", arguments: [
        "form-data; name", "form-data; name=", "form-data; name=\"unterminated",
        "form-data; name=a; NAME=b", "form-data; name=\"a\"junk",
        "form-data; name=\"a\r\nb\"", "form-data; =a", "form-data; name=a;"
    ])
    func malformedMIME(_ value: String) {
        #expect(parseMIMEParameters(value) == nil)
    }

    @Test("safe static components reject traversal", arguments: ["", ".", "..", "a/b", "a\\b", "a\0b", "\u{7f}"])
    func unsafeComponents(_ value: String) {
        #expect(!isSafeStaticFilePathComponent(value))
    }

    @Test("path parsing decodes exactly once")
    func pathParsing() throws {
        let req = try request("/ASSETS/a%20b/%252e%252e")
        #expect(safeStaticFilePathComponents(for: req, removing: ["assets"]) == ["a b", "%2e%2e"])
        #expect(safeStaticFilePathComponents(for: req, removing: ["different"]) == nil)
        #expect(routePathSegments(["/assets/", "css/main"]) == ["assets", "css", "main"])
    }

    @Test("containment checks path boundaries")
    func containment() {
        let base = URL(fileURLWithPath: "/srv/public", isDirectory: true)
        #expect(isStaticFileURL(URL(fileURLWithPath: "/srv/public/a"), containedIn: base))
        #expect(!isStaticFileURL(URL(fileURLWithPath: "/srv/publicity/a"), containedIn: base))
        #expect(!isStaticFileURL(base, containedIn: base))
        #expect(!isStaticFileURL(base, containedIn: URL(fileURLWithPath: "/")))
    }

    @Test("filesystem probe distinguishes regular, missing, directory and escaped paths")
    func fileProbe() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("content".utf8).write(to: root.appendingPathComponent("file"))
        if case .file = probeStaticFile(baseURL: root, relativeComponents: ["file"]) {} else {
            Issue.record("Expected regular file")
        }
        for components in [["missing"], [], [".."]] {
            if case .notFound = probeStaticFile(baseURL: root, relativeComponents: components) {} else {
                Issue.record("Expected missing, directory or escaped path to be rejected")
            }
        }
        try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("escape").path, withDestinationPath: "/etc/hosts")
        if case .notFound = probeStaticFile(baseURL: root, relativeComponents: ["escape"]) {} else {
            Issue.record("Expected symlink escape rejection")
        }
    }

    @Test("data routes preserve middleware headers")
    func dataRouteHeaders() async throws {
        var app = HTTPApplication()
        app.middleware { context in
            context.response.headers.add(name: "x-request-id", value: "123")
            return .next
        }
        app.get { _ -> Data in Data("ok".utf8) }
        var context = HTTPContext(request: try request())
        _ = try await app.handler.routeWithDecision(context: &context)
        #expect(context.response.headers.first(name: "x-request-id") == "123")
        #expect(context.response.body?.readableBytes == 2)
    }

    @Test("direct router rejects oversized unknown requests without stale body")
    func unmatchedLimit() async throws {
        let router = DefaultHTTPRoutingHandler(maximumBodySize: 1)
        var context = HTTPContext(request: try request("/missing", body: HTTPBody(string: "big")))
        context.response.body = HTTPBody(string: "stale")
        _ = try await router.routeWithDecision(context: &context)
        #expect(context.response.status == .payloadTooLarge)
        #expect(context.response.body == nil)
    }

    @Test("205 responses do not carry content")
    func resetContent() {
        var response = HTTPResponse(status: .resetContent, body: HTTPBody(string: "invalid"))
        prepareHTTPResponse(&response, method: .GET, version: .http1_1)
        #expect(response.body == nil)
        #expect(response.headers.first(name: "content-length") == "0")
    }

    @Test("invalid header bytes never reach the wire", arguments: [UInt8(0), 10, 13, 31, 127])
    func invalidHeader(_ byte: UInt8) {
        var response = HTTPResponse(headers: HTTPHeaders([("x-test", String(decoding: [byte], as: UTF8.self))]))
        prepareHTTPResponse(&response, method: .GET, version: .http1_1)
        #expect(response.status == .internalServerError)
    }

    @Test("multipart preserves binary payloads and stops after closing delimiter")
    func binaryMultipart() throws {
        let payload = Data((0...255).map(UInt8.init))
        let body = Data("--b\r\nContent-Disposition: form-data; name=\"upload\"\r\n\r\n".utf8)
            + payload + Data("\r\n--b--".utf8)
        var stream = try #require(MultipartFormStream(data: body, contentType: "multipart/form-data; boundary=b"))
        #expect(stream.next()?.data == payload)
        #expect(stream.next() == nil)
        #expect(stream.next() == nil)
        #expect(!stream.isMalformed)
    }

    @Test("every truncation of a valid multipart message is rejected")
    func truncatedMultipart() throws {
        struct Form: Decodable { let field: String }
        let body = Data("--b\r\nContent-Disposition: form-data; name=\"field\"\r\n\r\nvalue\r\n--b--".utf8)
        for length in 0..<body.count {
            if let stream = MultipartFormStream(data: Data(body.prefix(length)), contentType: "multipart/form-data; boundary=b") {
                #expect(throws: (any Error).self) {
                    try MultipartFormDecoding(stream: stream).decode(Form.self)
                }
            }
        }
    }
}
