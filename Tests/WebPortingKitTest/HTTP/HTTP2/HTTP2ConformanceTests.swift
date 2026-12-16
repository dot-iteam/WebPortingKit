import Foundation
import Testing
@testable import WebPortingKit

@Suite("HTTP/2 conformance regressions")
struct HTTP2ConformanceTests {
    @Test func sparseStreamHistoryIsBounded() async throws {
        let connection = HTTP2Connection(connection: NativeWireConnection(), exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: .init())
        // Empty fields are rejected, but the opened identifier still advances.
        for id in stride(from: 3, through: 1023, by: 4) {
            try await connection.headers(.init(type: 1, flags: 5, stream: id, payload: Data()))
        }
        #expect(await connection.skippedStreamRanges.count == 256)
        await #expect(throws: HTTP2Failure.excessiveLoad) {
            try await connection.headers(.init(type: 1, flags: 5, stream: 1027, payload: Data()))
        }
        #expect(HTTP2Failure.excessiveLoad.code == 11)
        await connection.terminate()
    }

    @Test func headersAfterRemoteEndUseStreamClosed() async throws {
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: .init())
        await connection.installTestStream(1)
        try await connection.finishRequest(1)
        try await connection.headers(.init(type: 1, flags: 5, stream: 1, payload: Data()))
        let reset = try #require(try decodeTestFrames(wire.bytes).last { $0.type == 3 })
        #expect(HTTP2Frame.integer(reset.payload) == 5)
        await connection.terminate()
    }

    @Test func skippedIdentifierCannotOpenLater() async throws {
        let connection = HTTP2Connection(connection: NativeWireConnection(), exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: .init())
        let fields: HTTPHeaders = [":method": "GET", ":scheme": "https", ":path": "/", ":authority": "a"]
        let block = HPACKEncoder.encode(fields)
        try await connection.headers(.init(type: 1, flags: 5, stream: 5, payload: block))
        await #expect(throws: HTTP2Failure.protocolError) {
            try await connection.headers(.init(type: 1, flags: 5, stream: 3, payload: block))
        }
        await connection.terminate()
    }
}
