import Testing
@testable import WebPortingKit

@Suite("Buffered application transport contract")
struct BufferedApplicationTests {
    private actor Wire: HTTP1Transport {
        var pending: HTTPBody?
        var output = HTTPBody()
        var writes = 0
        var closes = 0

        init(_ input: String) { pending = HTTPBody(string: input) }

        func read(maximumBytes: Int) async -> HTTPBody? {
            defer { pending = nil }
            return pending
        }

        func write(_ body: HTTPBody) async {
            writes += 1
            output.append(body)
        }

        func close() async { closes += 1 }

        func result() -> (text: String, writes: Int) {
            #expect(closes == 1)
            return (output.getString(at: 0, length: output.count) ?? "", writes)
        }
    }

    private func send(
        _ input: String,
        limits: HTTPServerLimits = .init(),
        handle: @escaping @Sendable (HTTP1Request) -> HTTPResponse
    ) async throws -> (text: String, writes: Int) {
        let wire = Wire(input)
        let policy = HTTP1Connection.ApplicationPolicy(
            limits: limits, routeLimit: { _ in 4 }, beginBody: { true }, finishRejection: {}
        )
        try await HTTP1Connection.serveBuffered(wire, policy: policy) { handle($0) }
        return await wire.result()
    }

    @Test func rejectsBeforeReadingAnOversizedBody() async throws {
        for fields in ["Content-Length: 5\r\n\r\n", "Transfer-Encoding: chunked\r\n\r\n5\r\n",
                       "Transfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n2\r\n"] {
            let result = try await send("POST / HTTP/1.1\r\nHost: a\r\n" + fields) { _ in
                Issue.record("Dispatched an oversized request")
                return HTTPResponse()
            }
            #expect(result.text.hasPrefix("HTTP/1.1 413 "))
            #expect(result.writes == 1)
        }
    }

    @Test func validateBeforeNormalizingAbsoluteTargets() async throws {
        let result = try await send("GET http://a/path HTTP/1.1\r\nHost: a\r\nHost: b\r\n\r\n") { _ in
            Issue.record("Accepted duplicate Host headers")
            return HTTPResponse()
        }
        #expect(result.text.hasPrefix("HTTP/1.1 400 "))
        let valid = try await send("GET http://a/path HTTP/1.1\r\nHost: b\r\n\r\n") { request in
            #expect(request.head.uri == "/path")
            #expect(request.head.headers.first(name: "host") == "a")
            return HTTPResponse()
        }
        #expect(valid.text.hasPrefix("HTTP/1.1 200 "))
    }

    @Test func responsePreparationAndFraming() async throws {
        let get = "GET / HTTP/1.1\r\nHost: a\r\n\r\n"
        let head = try await send("HEAD / HTTP/1.1\r\nHost: a\r\n\r\n") { _ in
            HTTPResponse(headers: ["Content-Length": "45"])
        }
        #expect(head.text.contains("Content-Length: 45\r\n"))
        #expect(head.text.hasSuffix("\r\n\r\n"))
        let cached = try await send(get) { _ in HTTPResponse(status: .notModified) }
        #expect(!cached.text.contains("Content-Length"))
        let invalid = try await send(get) { _ in HTTPResponse(headers: ["X-Test": "a\r\nb"]) }
        #expect(invalid.text.hasPrefix("HTTP/1.1 500 "))
        let trailers = try await send(get) { _ in
            var response = HTTPResponse(body: HTTPBody(string: "abc"))
            response.trailers = ["Digest": "value"]
            return response
        }
        #expect(trailers.text.hasSuffix("\r\n\r\n3\r\nabc\r\n0\r\nDigest: value\r\n\r\n"))
        #expect(trailers.writes == 1)
    }

    @Test func enforcesHeaderAndResponseBudgets() async throws {
        var limits = HTTPServerLimits()
        limits.maximumHeaderCount = 1
        limits.maximumResponseBodyBytes = 5
        limits.maximumResponseChunkBytes = 2
        let extra = try await send("GET / HTTP/1.1\r\nHost: a\r\nA: b\r\n\r\n", limits: limits) { _ in
            Issue.record("Exceeded header budget")
            return HTTPResponse()
        }
        #expect(extra.text.hasPrefix("HTTP/1.1 431 "))
        let get = "GET / HTTP/1.1\r\nHost: a\r\n\r\n"
        let allowed = try await send(get, limits: limits) { _ in HTTPResponse(body: HTTPBody(string: "12345")) }
        #expect(allowed.text.hasSuffix("\r\n\r\n12345"))
        #expect(allowed.writes == 4)
        let excess = try await send(get, limits: limits) { _ in HTTPResponse(body: HTTPBody(string: "123456")) }
        #expect(excess.text.hasPrefix("HTTP/1.1 500 "))
    }
}
