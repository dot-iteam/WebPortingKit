import Foundation
import Testing
@testable import WebPortingKit

private actor LimitedResponseProducer {
    var remaining: Int
    var terminated = false
    init(_ count: Int) { remaining = count }
    func next(_ size: Int) -> HTTPBody? {
        guard remaining > 0 else { return nil }
        let count = min(size, remaining)
        remaining -= count
        return HTTPBody(data: Data(repeating: 120, count: count))
    }
    func stop() { terminated = true }
}

@Suite("Total response body limits")
struct ResponseBodyLimitTests {
    @Test func fifteenMiBResponseFitsDefaultBudget() async throws {
        let size = 15 * 1024 * 1024
        var app = HTTPApplication()
        app.get { _ in HTTPResponse(body: HTTPBody(data: Data(repeating: 120, count: size))) }
        let result = await wireResponse(requestWire(), app: app)
        #expect(result.hasPrefix("HTTP/1.1 200"))
        let delimiter = try #require(result.range(of: "\r\n\r\n"))
        #expect(result[delimiter.upperBound...].utf8.count == size)
    }

    @Test func defaultsAndValidation() throws {
        var limits = HTTPServerLimits()
        #expect(limits.totalRequestBodyByteLimit == 1024 * 1024)
        #expect(limits.totalResponseBodyByteLimit == 64 * 1024 * 1024)
        limits.maximumResponseBodyBytes = 0
        try limits.validate()
        #expect(limits.totalResponseBodyByteLimit == 0)
        limits.maximumResponseBodyBytes = -1
        #expect(throws: HTTPServerError.self) { try limits.validate() }
    }

    @Test func budgetIsOverflowSafeAndIncludesEveryChunk() throws {
        var budget = HTTPResponseBodyBudget(remaining: Int.max)
        try budget.consume(Int.max - 1)
        #expect(throws: HTTPResponseBodyLimitExceeded.self) { try budget.consume(2) }
        #expect(budget.remaining == 1)
        try budget.consume(1)
        try budget.consume(0)
        #expect(throws: HTTPResponseBodyLimitExceeded.self) { try budget.consume(1) }
        #expect(throws: HTTPResponseBodyLimitExceeded.self) { try budget.consume(-1) }
    }

    @Test(arguments: [0, 8, 9])
    func bufferedHTTP1(_ count: Int) async {
        var limits = HTTPServerLimits()
        limits.maximumRequestBodyBytes = 1
        limits.maximumResponseBodyBytes = 8
        limits.maximumResponseChunkBytes = 2
        var app = HTTPApplication()
        app.get { _ in HTTPResponse(body: HTTPBody(data: Data(repeating: 120, count: count))) }
        let result = await wireResponse(requestWire(), app: app, limits: limits)
        #expect(result.hasPrefix(count <= 8 ? "HTTP/1.1 200" : "HTTP/1.1 500"))
        if count <= 8 { #expect(result.hasSuffix(String(repeating: "x", count: count))) }
    }

    @Test(arguments: [8, 9])
    func streamingHTTP1(_ count: Int) async throws {
        var limits = HTTPServerLimits()
        limits.maximumResponseBodyBytes = 8
        limits.maximumResponseChunkBytes = 4
        let producer = LimitedResponseProducer(count)
        let stream = try HTTPBodyStream(next: { await producer.next($0) }, onTermination: { await producer.stop() })
        var app = HTTPApplication()
        app.get { _ in HTTPResponse(stream: stream) }
        let result = await wireResponse(requestWire(), app: app, limits: limits)
        #expect(result.hasPrefix("HTTP/1.1 200"))
        #expect(result.hasSuffix("0\r\n\r\n") == (count == 8))
        #expect(await producer.terminated)
    }

    @Test(arguments: [false, true], [8, 9])
    func http2BodyLimit(_ streaming: Bool, _ count: Int) async throws {
        var limits = HTTPServerLimits()
        limits.maximumResponseBodyBytes = 8
        limits.maximumResponseChunkBytes = 4
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 1), limits: limits)
        await connection.installTestStream(1)
        let producer = LimitedResponseProducer(count)
        let stream = try HTTPBodyStream(next: { await producer.next($0) }, onTermination: { await producer.stop() })
        let response = streaming ? HTTPResponse(stream: stream) : HTTPResponse(body: HTTPBody(data: Data(repeating: 120, count: count)))
        if count > 8 {
            await #expect(throws: HTTPResponseBodyLimitExceeded.self) { try await connection.respond(response, stream: 1) }
        } else { try await connection.respond(response, stream: 1) }
        let frames = try decodeTestFrames(wire.bytes)
        #expect(frames.filter { $0.type == 0 }.reduce(0) { $0 + $1.payload.count } <= 8)
        #expect(frames.contains { $0.type == 0 && $0.flags & 1 != 0 } == (count == 8))
        if streaming, count > 8 { #expect(await producer.terminated) }
        await stream.cancel()
        await connection.terminate()
    }
}
