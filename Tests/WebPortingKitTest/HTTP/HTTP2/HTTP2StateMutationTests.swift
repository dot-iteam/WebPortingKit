import Foundation
import Testing
@testable import WebPortingKit

private actor FiniteHTTP2Wire: NativeConnection {
    var input: Data
    let fragmentSize: Int
    nonisolated let output = NativeWireConnection()
    init(_ input: Data, fragmentSize: Int) { self.input = input; self.fragmentSize = fragmentSize }
    func receive(maximumBytes: Int) -> NativeReceive {
        let bytes = Data(input.prefix(min(maximumBytes, fragmentSize)))
        input.removeFirst(bytes.count)
        return NativeReceive(bytes: bytes, isEOF: input.isEmpty)
    }
    func send(_ bytes: Data) throws { try output.send(bytes) }
    nonisolated func close() { output.close() }
}

@Suite("HTTP/2 state mutation stress", .timeLimit(.minutes(1)))
struct HTTP2StateMutationTests {
    @Test func fragmentedMutationsTerminateWithBoundedState() async throws {
        var random = SeededParserTests.Generator()
        let fields: HTTPHeaders = [":method": "POST", ":scheme": "https", ":path": "/", ":authority": "a"]
        let seed = HTTP2Frame(type: 1, flags: 4, stream: 1, payload: HPACKEncoder.encode(fields)).bytes
            + HTTP2Frame(type: 0, flags: 1, stream: 1, payload: Data("abc".utf8)).bytes
            + HTTP2Frame(type: 8, flags: 0, stream: 0, payload: Data([0, 0, 0, 1])).bytes
        for _ in 0..<1000 {
            var mutated = Array(seed)
            for _ in 0..<3 {
                mutated[Int(random.next() % UInt64(mutated.count))] = UInt8(truncatingIfNeeded: random.next() >> 32)
            }
            let input = Data("PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n".utf8)
                + HTTP2Frame(type: 4, flags: 0, stream: 0, payload: Data()).bytes + Data(mutated)
            let wire = FiniteHTTP2Wire(input, fragmentSize: 1 + Int(random.next() % 37))
            let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: .init())
            await connection.run()
            #expect(await connection.closed)
            #expect(await connection.streams.isEmpty)
            #expect(await connection.receiveWindow >= 0)
            #expect(await connection.skippedStreamRanges.count <= 256)
            let frames = try decodeTestFrames(wire.output.bytes)
            #expect(frames.allSatisfy { $0.payload.count <= 16384 })
        }
    }

    @Test func oversizedFrameAttemptsFrameSizeGoaway() async throws {
        let input = Data("PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n".utf8)
            + HTTP2Frame(type: 4, flags: 0, stream: 0, payload: Data()).bytes
            + HTTP2Frame(type: 0, flags: 0, stream: 1, payload: Data(repeating: 0, count: 16385)).bytes
        let wire = FiniteHTTP2Wire(input, fragmentSize: 16384)
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: .init())
        await connection.run()
        let goaway = try #require(try decodeTestFrames(wire.output.bytes).last { $0.type == 7 })
        #expect(HTTP2Frame.integer(Data(goaway.payload.dropFirst(4))) == 6)
        #expect(wire.output.isClosed)
    }
}
