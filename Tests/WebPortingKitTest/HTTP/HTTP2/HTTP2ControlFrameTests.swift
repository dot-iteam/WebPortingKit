import Foundation
import Testing
@testable import WebPortingKit

@Suite("HTTP/2 control frame validation")
struct HTTP2ControlFrameTests {
    @Test func pingAcknowledgesOnceAndExtensionsAreIgnored() async throws {
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: .init())
        let payload = Data((0..<8).map(UInt8.init))
        try await connection.process(.init(type: 6, flags: 0, stream: 0, payload: payload))
        try await connection.process(.init(type: 6, flags: 1, stream: 0, payload: payload))
        try await connection.process(.init(type: 255, flags: 255, stream: 0, payload: payload))
        let frames = try decodeTestFrames(wire.bytes)
        #expect(frames.count == 1)
        #expect(frames.first?.type == 6)
        #expect(frames.first?.flags == 1)
        #expect(frames.first?.payload == payload)
        await connection.terminate()
    }

    @Test func priorityErrorsAreScopedToTheirStream() async throws {
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: .init())
        await connection.installTestStream(1)
        await connection.installTestStream(3)
        try await connection.process(.init(type: 2, flags: 0, stream: 1, payload: Data([0, 0, 0, 1, 0])))
        #expect(await connection.streams[1] == nil)
        #expect(await connection.streams[3] != nil)
        try await connection.process(.init(type: 2, flags: 0, stream: 3, payload: Data()))
        #expect(await connection.streams[3] == nil)
        let resets = try decodeTestFrames(wire.bytes).filter { $0.type == 3 }
        #expect(resets.map { HTTP2Frame.integer($0.payload) } == [1, 6])
        #expect(await connection.closed == false)
        await connection.terminate()
    }

    @Test func controlFramesRejectInvalidConnectionShapes() async {
        let invalid: [HTTP2Frame] = [
            .init(type: 2, flags: 0, stream: 0, payload: Data(repeating: 0, count: 5)),
            .init(type: 3, flags: 0, stream: 0, payload: Data(repeating: 0, count: 4)),
            .init(type: 3, flags: 0, stream: 1, payload: Data(repeating: 0, count: 4)),
            .init(type: 4, flags: 0, stream: 1, payload: Data()),
            .init(type: 4, flags: 1, stream: 0, payload: Data([0])),
            .init(type: 4, flags: 0, stream: 0, payload: Data([0])),
            .init(type: 4, flags: 0, stream: 0, payload: Data([0, 2, 0, 0, 0, 2])),
            .init(type: 4, flags: 0, stream: 0, payload: Data([0, 5, 0, 0, 0, 1])),
            .init(type: 5, flags: 0, stream: 1, payload: Data()),
            .init(type: 6, flags: 0, stream: 1, payload: Data(repeating: 0, count: 8)),
            .init(type: 6, flags: 0, stream: 0, payload: Data()),
            .init(type: 7, flags: 0, stream: 1, payload: Data(repeating: 0, count: 8)),
            .init(type: 7, flags: 0, stream: 0, payload: Data()),
            .init(type: 8, flags: 0, stream: 0, payload: Data()),
            .init(type: 8, flags: 0, stream: 1, payload: Data([0, 0, 0, 1]))
        ]
        for frame in invalid {
            let connection = HTTP2Connection(connection: NativeWireConnection(), exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: .init())
            await #expect(throws: HTTP2Failure.self) { try await connection.process(frame) }
            await connection.terminate()
        }
    }
}
