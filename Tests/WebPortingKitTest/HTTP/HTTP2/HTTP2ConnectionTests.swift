import Foundation
import Testing
@testable import WebPortingKit

@Suite("HTTP/2 wire contracts", .timeLimit(.minutes(1)))
struct HTTP2ConnectionTests {
    private struct Frame {
        let type: UInt8
        let flags: UInt8
        let stream: Int
        let payload: Data
    }
    // Independent framing reader for assertions; no production decoder involved.
    private func frames(_ data: Data) -> [Frame] {
        let bytes = Array(data)
        var offset = 0
        var result: [Frame] = []
        while offset + 9 <= bytes.count {
            let length = Int(bytes[offset]) << 16 | Int(bytes[offset + 1]) << 8 | Int(bytes[offset + 2])
            guard offset + 9 + length <= bytes.count else { break }
            let id = bytes[(offset + 5)..<(offset + 9)].reduce(0) { ($0 << 8) | Int($1) } & 0x7fffffff
            result.append(Frame(type: bytes[offset + 3], flags: bytes[offset + 4], stream: id,
                                payload: Data(bytes[(offset + 9)..<(offset + 9 + length)])))
            offset += 9 + length
        }
        return result
    }
    private func request(_ path: String, id: Int) -> Data {
        HTTP2Frame(type: 1, flags: 5, stream: id, payload: HPACKEncoder.encode(HTTPHeaders([
            (":method", "GET"), (":scheme", "https"), (":authority", "localhost"), (":path", path)
        ]))).bytes
    }
    private func preface() -> Data {
        Data("PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n".utf8) + HTTP2Frame(type: 4, flags: 0, stream: 0, payload: Data()).bytes
    }

    @Test func streamsProgressIndependently() async throws {
        let gate = ServerLifecycleFoundationTests.BindGate()
        var app = HTTPApplication()
        app.get("slow") { _ in await gate.wait(); return HTTPResponse(body: HTTPBody(string: "slow")) }
        app.get("fast") { _ in HTTPResponse(body: HTTPBody(string: "fast")) }
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: app, maximumBodySize: 100), limits: .init())
        let work = Task { await connection.run() }
        wire.feed(preface() + request("/slow", id: 1) + request("/fast", id: 3))
        for _ in 0..<200 {
            if frames(wire.bytes).contains(where: { $0.stream == 3 && $0.type == 0 && $0.flags & 1 != 0 }) { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        let before = frames(wire.bytes)
        #expect(before.contains { $0.stream == 3 && String(decoding: $0.payload, as: UTF8.self) == "fast" })
        #expect(!before.contains { $0.stream == 1 && $0.type == 0 })
        await gate.release()
        for _ in 0..<200 {
            if frames(wire.bytes).contains(where: { $0.stream == 1 && $0.type == 0 && $0.flags & 1 != 0 }) { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(frames(wire.bytes).contains { $0.stream == 1 && String(decoding: $0.payload, as: UTF8.self) == "slow" })
        await connection.drain()
        await work.value
        #expect(frames(wire.bytes).contains { $0.type == 7 })
    }

    @Test(arguments: [UInt8(0), 6, 9])
    func invalidFirstFrameClosesWithProtocolError(_ type: UInt8) async {
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: .init())
        wire.feed(Data("PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n".utf8) + HTTP2Frame(type: type, flags: 0, stream: 0, payload: Data()).bytes)
        await connection.run()
        let goaway = frames(wire.bytes).last { $0.type == 7 }
        #expect(goaway?.payload.suffix(4) == Data([0, 0, 0, 1]))
        #expect(wire.isClosed)
    }

    @Test func invalidSettingsAndWindowOverflow() async {
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: .init())
        await #expect(throws: HTTP2Failure.self) {
            try await connection.settings(HTTP2Frame(type: 4, flags: 0, stream: 0, payload: Data([0, 4, 128, 0, 0, 0])))
        }
        await #expect(throws: HTTP2Failure.self) {
            try await connection.windowUpdate(HTTP2Frame(type: 8, flags: 0, stream: 0, payload: Data([127, 255, 255, 255])))
        }
        await #expect(throws: HTTP2Failure.self) {
            try await connection.windowUpdate(HTTP2Frame(type: 8, flags: 0, stream: 0, payload: Data([0, 0, 0, 0])))
        }
    }
}
