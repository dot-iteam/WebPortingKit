import Foundation
import Testing
@testable import WebPortingKit

@Suite("HTTP/2 closed stream ownership")
struct HTTP2ClosedStreamTests {
    @Test func resetHistoryIsBoundedAndDuplicateResetsDoNotConsumeCapacity() async throws {
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: .init())
        for id in stride(from: 1, through: 511, by: 2) {
            await connection.reset(id)
            await connection.reset(id)
        }
        #expect(await connection.resetStreams.count == 256)
        #expect(await connection.closed == false)
        await connection.reset(513)
        #expect(await connection.closed)
        #expect(await connection.resetStreams.count == 256)
        let frames = try decodeTestFrames(wire.bytes)
        #expect(frames.filter { $0.type == 3 }.count == 256)
        #expect(frames.last?.type == 7)
        #expect(frames.last.map { HTTP2Frame.integer(Data($0.payload.suffix(4))) } == 11)
    }

    @Test func completedStreamHeadersFailTheConnection() async throws {
        let connection = HTTP2Connection(connection: NativeWireConnection(), exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: .init())
        await connection.installTestStream(1)
        await connection.remove(1)
        do {
            try await connection.headers(.init(type: 1, flags: 5, stream: 1, payload: Data()))
            Issue.record("Closed stream HEADERS must fail the connection")
        } catch let error as HTTP2Failure { #expect(error.code == 5) }
        await connection.terminate()
    }

    @Test func localResetDiscardsLateFramesButPreservesCompressionAndCredit() async throws {
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: .init())
        await connection.installTestStream(1)
        await connection.reset(1)
        await connection.reset(1)
        // A literal with incremental indexing adds x:y to the shared dynamic table.
        try await connection.headers(.init(type: 1, flags: 4, stream: 1, payload: Data([0x40, 1, 120, 1, 121])))
        try await connection.data(.init(type: 0, flags: 0, stream: 1, payload: Data([1, 2, 3])))
        var decoder = await connection.decoder
        #expect(try decoder.decode(Data([0xbe])).first(name: "x") == "y")
        #expect(await connection.receiveWindow == 65535)
        #expect(try decodeTestFrames(wire.bytes).filter { $0.type == 3 }.count == 1)
        await connection.terminate()
    }

    @Test func peerResetCannotTriggerAnotherResetFromCancelledWork() async throws {
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: .init())
        await connection.installTestStream(1)
        try await connection.process(.init(type: 3, flags: 0, stream: 1, payload: Data([0, 0, 0, 8])))
        await connection.reset(1, code: 2)
        #expect(try decodeTestFrames(wire.bytes).allSatisfy { $0.type != 3 })
        for frame in [
            HTTP2Frame(type: 0, flags: 0, stream: 1, payload: Data([1])),
            HTTP2Frame(type: 1, flags: 5, stream: 1, payload: Data())
        ] {
            do {
                try await connection.process(frame)
                Issue.record("Frames after the peer reset must fail the connection")
            } catch let error as HTTP2Failure { #expect(error.code == 5) }
        }
        await connection.terminate()
    }
}
