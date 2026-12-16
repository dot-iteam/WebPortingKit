import Foundation
import Testing
@testable import WebPortingKit

@Suite("HTTP/2 generic live streams", .timeLimit(.minutes(1)))
struct HTTP2LiveConnectionTests {
    private func headers(id: Int = 1, method: String = "CONNECT", protocolName: String? = "echo", end: Bool = false) -> HTTP2Frame {
        var fields: HTTPHeaders = [":method": method, ":scheme": "https", ":authority": "localhost", ":path": "/live"]
        if let protocolName { fields.add(name: ":protocol", value: protocolName) }
        return HTTP2Frame(type: 1, flags: end ? 5 : 4, stream: id, payload: HPACKEncoder.encode(fields))
    }

    private func waitFor(_ wire: NativeWireConnection, _ predicate: ([HTTP2Frame]) -> Bool) async throws {
        for _ in 0..<400 {
            if predicate(try decodeTestFrames(wire.bytes)) { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Timed out waiting for HTTP/2 frames")
    }

    @Test func echoAndOrdinaryRequestShareConnection() async throws {
        var app = HTTPApplication()
        app.connectionEndpoint("/live", method: .CONNECT) { request in
            #expect(request.connectionProtocol == "echo")
            #expect(request.bodyStream == nil)
            return HTTPConnectionUpgrade(protocolName: "echo") { stream in
                while let body = try await stream.read() { try await stream.write(body) }
                // Peer END_STREAM only closes the read direction.
                try await stream.write(HTTPBody(string: "done"))
            }
        }
        app.get("live") { _ in HTTPResponse(body: HTTPBody(string: "ordinary")) }
        var limits = HTTPServerLimits()
        limits.maximumRequestBodyBytes = 1
        limits.maximumResponseBodyBytes = 8
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: app, maximumBodySize: 1), limits: limits)
        let work = Task { await connection.run() }
        wire.feed(Data("PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n".utf8) + HTTP2Frame(type: 4, flags: 0, stream: 0, payload: Data()).bytes)
        try await waitFor(wire) { $0.contains { $0.type == 4 && $0.flags == 0 } }
        let settings = try #require(decodeTestFrames(wire.bytes).first { $0.type == 4 && $0.flags == 0 })
        #expect(settings.payload.suffix(6) == Data([0, 8, 0, 0, 0, 1]))
        wire.feed(headers().bytes)
        try await waitFor(wire) { $0.contains { $0.type == 1 && $0.stream == 1 } }
        // Live traffic exceeds both ordinary body totals, but remains queue bounded.
        wire.feed(HTTP2Frame(type: 0, flags: 0, stream: 1, payload: Data("hello".utf8)).bytes)
        try await waitFor(wire) { $0.contains { $0.type == 0 && $0.stream == 1 && $0.payload == Data("hello".utf8) } }
        // Complete an ordinary request while the live session remains open.
        wire.feed(headers(id: 3, method: "GET", protocolName: nil, end: true).bytes)
        try await waitFor(wire) { $0.contains { $0.stream == 3 && $0.type == 0 && $0.flags & 1 != 0 } }
        wire.feed(HTTP2Frame(type: 0, flags: 1, stream: 1, payload: Data("again".utf8)).bytes)
        try await waitFor(wire) { $0.contains { $0.stream == 1 && $0.type == 0 && $0.flags & 1 != 0 } }
        let frames = try decodeTestFrames(wire.bytes)
        #expect(frames.contains { $0.stream == 3 && $0.payload == Data("ordinary".utf8) })
        #expect(frames.contains { $0.stream == 1 && $0.payload == Data("again".utf8) })
        #expect(frames.contains { $0.stream == 1 && $0.payload == Data("done".utf8) })
        #expect(!wire.isClosed)
        await connection.drain()
        await work.value
    }

    @Test func blockedWriterDoesNotBlockOtherStreamsAndResetUnblocksIt() async throws {
        var app = HTTPApplication()
        app.connectionEndpoint("/live", method: .CONNECT) { _ in
            HTTPConnectionUpgrade(protocolName: "echo") { stream in
                try await stream.write(HTTPBody(string: "blocked"))
                Issue.record("Write should have been cancelled")
            }
        }
        app.get("live") { _ in HTTPResponse(status: .noContent) }
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: app, maximumBodySize: 100), limits: .init())
        try await connection.settings(.init(type: 4, flags: 0, stream: 0, payload: Data([0, 4, 0, 0, 0, 0])))
        try await connection.headers(headers())
        try await waitFor(wire) { $0.contains { $0.stream == 1 && $0.type == 1 } }
        try await connection.headers(headers(id: 3, method: "GET", protocolName: nil, end: true))
        try await waitFor(wire) { $0.contains { $0.stream == 3 && $0.type == 0 && $0.flags & 1 != 0 } }
        #expect(try !decodeTestFrames(wire.bytes).contains { $0.stream == 1 && $0.type == 0 })
        try await connection.process(.init(type: 3, flags: 0, stream: 1, payload: Data([0, 0, 0, 8])))
        for _ in 0..<200 {
            if await connection.activeHandlers == 0 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await connection.activeHandlers == 0)
        #expect(!wire.isClosed)
        await connection.terminate()
    }

    @Test func flowControlResumesLiveWriter() async throws {
        var app = HTTPApplication()
        app.connectionEndpoint("/live", method: .CONNECT) { _ in
            HTTPConnectionUpgrade(protocolName: "echo") { stream in try await stream.write(HTTPBody(string: "hello")) }
        }
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: app, maximumBodySize: 1), limits: .init())
        try await connection.settings(.init(type: 4, flags: 0, stream: 0, payload: Data([0, 4, 0, 0, 0, 2])))
        try await connection.headers(headers(end: true))
        try await waitFor(wire) { $0.contains { $0.stream == 1 && $0.type == 0 && $0.payload == Data("he".utf8) } }
        try await connection.windowUpdate(.init(type: 8, flags: 0, stream: 1, payload: Data([0, 0, 0, 3])))
        try await waitFor(wire) { $0.contains { $0.stream == 1 && $0.type == 0 && $0.flags & 1 != 0 } }
        let payload = try decodeTestFrames(wire.bytes).filter { $0.stream == 1 && $0.type == 0 }.reduce(into: Data()) { $0.append($1.payload) }
        #expect(payload == Data("hello".utf8))
        await connection.terminate()
    }

    @Test(arguments: [false, true]) func rejectionOrMismatchNeverInvokesLiveHandler(_ mismatch: Bool) async throws {
        var app = HTTPApplication()
        app.endpoint("/live", method: .CONNECT) { _ -> HTTPEndpointResult in
            if !mismatch { return .response(HTTPResponse(status: .forbidden)) }
            return .connection(HTTPConnectionUpgrade(protocolName: "different") { _ in Issue.record("Unexpected live handler") })
        }
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: app, maximumBodySize: 100), limits: .init())
        try await connection.headers(headers())
        try await waitFor(wire) { $0.contains { $0.stream == 1 && $0.type == 3 } }
        let frames = try decodeTestFrames(wire.bytes)
        if !mismatch {
            var decoder = HPACKDecoder(maximumHeaderBytes: 16384, maximumHeaderCount: 100)
            let response = try #require(frames.first { $0.stream == 1 && $0.type == 1 })
            #expect(try decoder.decode(response.payload).first(name: ":status") == "403")
        } else { #expect(!frames.contains { $0.type == 1 }) }
        #expect(!wire.isClosed)
        await connection.terminate()
    }

    @Test(arguments: ["GET", "", "bad/name"]) func malformedProtocolIsRejected(_ value: String) throws {
        var fields: HTTPHeaders = [":method": value == "GET" ? "GET" : "CONNECT", ":scheme": "https", ":authority": "localhost", ":path": "/live", ":protocol": value]
        #expect(throws: HTTP2Failure.self) { try HTTP2RequestFields.head(fields) }
        fields.replaceOrAdd(name: ":method", value: "CONNECT")
        fields.replaceOrAdd(name: ":protocol", value: "echo")
        #expect(try HTTP2RequestFields.head(fields).connectionProtocol == "echo")
    }

    @Test(arguments: [false, true]) func idleOrShutdownCancelsPendingRead(_ shutdown: Bool) async throws {
        var app = HTTPApplication()
        app.connectionEndpoint("/live", method: .CONNECT) { _ in
            HTTPConnectionUpgrade(protocolName: "echo") { stream in _ = try await stream.read() }
        }
        var limits = HTTPServerLimits()
        limits.connectionIdleTimeoutSeconds = 1
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: app, maximumBodySize: 100), limits: limits)
        try await connection.headers(headers())
        try await waitFor(wire) { $0.contains { $0.stream == 1 && $0.type == 1 } }
        if shutdown { await connection.drain() }
        try await waitFor(wire) { $0.contains { $0.stream == 1 && $0.type == 3 } }
        for _ in 0..<200 {
            if await connection.activeHandlers == 0 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await connection.activeHandlers == 0)
        if !shutdown { #expect(!wire.isClosed) }
        await connection.terminate()
    }
    @Test func closingOneLiveStreamPreservesAnother() async throws {
        var app = HTTPApplication()
        app.connectionEndpoint("/live", method: .CONNECT) { _ in
            HTTPConnectionUpgrade(protocolName: "echo") { stream in
                while let body = try await stream.read() {
                    if body.data == Data("close".utf8) { await stream.close(); return }
                    try await stream.write(body)
                }
            }
        }
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: app, maximumBodySize: 1), limits: .init())
        try await connection.headers(headers())
        try await connection.headers(headers(id: 3))
        try await waitFor(wire) { frames in
            frames.filter { $0.type == 1 }.count == 2
        }
        try await connection.data(.init(type: 0, flags: 0, stream: 1, payload: Data("close".utf8)))
        try await waitFor(wire) { $0.contains { $0.stream == 1 && $0.type == 3 } }
        try await connection.data(.init(type: 0, flags: 1, stream: 3, payload: Data("survived".utf8)))
        try await waitFor(wire) { $0.contains { $0.stream == 3 && $0.type == 0 && $0.flags & 1 != 0 } }
        #expect(try decodeTestFrames(wire.bytes).contains { $0.stream == 3 && $0.payload == Data("survived".utf8) })
        #expect(!wire.isClosed)
        await connection.terminate()
    }

    @Test func middlewareRejectsBeforeNegotiation() async throws {
        var app = HTTPApplication()
        app.middleware { context in
            #expect(context.request.connectionProtocol == "echo")
            context.response = HTTPResponse(status: .forbidden)
            return .respond
        }
        app.connectionEndpoint("/live", method: .CONNECT) { _ in
            Issue.record("Middleware should prevent negotiation")
            return HTTPConnectionUpgrade(protocolName: "echo") { _ in Issue.record("Unexpected live handler") }
        }
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: app, maximumBodySize: 1), limits: .init())
        try await connection.headers(headers(end: true))
        try await waitFor(wire) { $0.contains { $0.stream == 1 && $0.type == 0 && $0.flags & 1 != 0 } }
        var decoder = HPACKDecoder(maximumHeaderBytes: 16384, maximumHeaderCount: 100)
        let response = try #require(decodeTestFrames(wire.bytes).first { $0.stream == 1 && $0.type == 1 })
        #expect(try decoder.decode(response.payload).first(name: ":status") == "403")
        await connection.terminate()
    }

}
