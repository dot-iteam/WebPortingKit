import Foundation
import Testing
@testable import WebPortingKit

@Suite("HTTP/2 streaming bodies", .timeLimit(.minutes(1)))
struct HTTP2BodyTests {
    @Test func paddedDataContinuationAndTrailers() async throws {
        var app = HTTPApplication()
        app.post { request -> HTTPResponse in
            let bytes = try await request.collectBody(upTo: 65535)
            let trailers = try await request.receivedTrailers()
            var response = HTTPResponse(stream: try HTTPBodyStream.bytes(bytes))
            response.trailers = trailers
            return response
        }
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: app, maximumBodySize: 65535), limits: .init())
        let work = Task { await connection.run() }
        let block = HPACKEncoder.encode(HTTPHeaders([(":method", "POST"), (":scheme", "https"), (":path", "/"), (":authority", "a"), ("content-length", "3")]))
        var input = Data("PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n".utf8)
        input += HTTP2Frame(type: 4, flags: 0, stream: 0, payload: Data()).bytes
        input += HTTP2Frame(type: 1, flags: 0, stream: 1, payload: Data(block.prefix(2))).bytes
        input += HTTP2Frame(type: 9, flags: 4, stream: 1, payload: Data(block.dropFirst(2))).bytes
        input += HTTP2Frame(type: 0, flags: 8, stream: 1, payload: Data([2, 97, 98, 99, 0, 0])).bytes
        input += HTTP2Frame(type: 1, flags: 5, stream: 1, payload: HPACKEncoder.encode(["digest": "done"])).bytes
        wire.feed(input)
        for _ in 0..<300 {
            if try decodeTestFrames(wire.bytes).contains(where: { $0.stream == 1 && $0.flags & 1 != 0 }) { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        let output = try decodeTestFrames(wire.bytes)
        let body = output.filter { $0.type == 0 }.reduce(into: Data()) { $0.append($1.payload) }
        #expect(body == Data("abc".utf8))
        let trailers = try #require(output.last { $0.type == 1 && $0.flags & 1 != 0 })
        var decoder = HPACKDecoder(maximumHeaderBytes: 1000, maximumHeaderCount: 10)
        #expect(try decoder.decode(trailers.payload).first(name: "digest") == "done")
        #expect(await connection.receiveWindow == 65535)
        await connection.drain()
        await work.value
    }

    @Test func incompleteHeaderHasFixedDeadline() async throws {
        let wire = NativeWireConnection()
        var limits = HTTPServerLimits()
        limits.requestTimeoutSeconds = 1
        limits.idleTimeoutSeconds = 30
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: limits)
        try await connection.headers(.init(type: 1, flags: 0, stream: 1, payload: Data([0x82])))
        for _ in 0..<15 {
            if wire.isClosed { break }
            try await Task.sleep(for: .milliseconds(100))
            if !wire.isClosed { try await connection.headers(.init(type: 9, flags: 0, stream: 1, payload: Data())) }
        }
        #expect(wire.isClosed)
        await connection.terminate()
    }

    @Test func resetRefundsUnreadBytesExactlyOnce() async throws {
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: .init())
        await connection.installTestStream(1)
        await connection.installTestStream(3)
        try await connection.data(.init(type: 0, flags: 8, stream: 1, payload: Data([1, 97, 0])))
        #expect(await connection.streams[1]?.receivedBytes == 1)
        #expect(await connection.receiveWindow == 65534)
        await connection.reset(1)
        #expect(await connection.receiveWindow == 65535)
        // A late consumer callback must not refund bytes twice.
        await connection.credit(1, count: 1)
        #expect(await connection.receiveWindow == 65535)
        #expect(await connection.streams[3] != nil)
        await connection.terminate()
    }
}
