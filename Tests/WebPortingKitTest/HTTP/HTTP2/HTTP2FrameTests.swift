import Foundation
import Testing
@testable import WebPortingKit

private actor FragmentedHTTP2Input: NativeConnection {
    var bytes: Data
    let fragment: Int
    init(_ bytes: Data, fragment: Int) { self.bytes = bytes; self.fragment = fragment }
    func receive(maximumBytes: Int) -> NativeReceive {
        let result = Data(bytes.prefix(min(fragment, maximumBytes)))
        bytes.removeFirst(result.count)
        return NativeReceive(bytes: result, isEOF: bytes.isEmpty)
    }
    func send(_ bytes: Data) {}
    nonisolated func close() {}
}

private struct YieldingHTTP2Output: NativeConnection {
    let output = NativeWireConnection()
    func receive(maximumBytes: Int) async throws -> NativeReceive { try await output.receive(maximumBytes: maximumBytes) }
    func send(_ bytes: Data) async throws { await Task.yield(); try output.send(bytes) }
    func close() { output.close() }
}

@Suite("HTTP/2 frame boundaries")
struct HTTP2FrameTests {
    @Test(arguments: [1, 2, 8, 9, 17, 16384])
    func fragmentedFramesAndEOF(_ size: Int) async throws {
        let preface = Data("PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n".utf8)
        let frame = HTTP2Frame(type: 0, flags: 1, stream: 0x7fffffff, payload: Data([0, 255, 42]))
        let input = FragmentedHTTP2Input(preface + frame.bytes, fragment: size)
        let reader = HTTP2FrameReader(connection: input)
        try await reader.preface()
        let decoded = try #require(await reader.next())
        #expect(decoded.stream == frame.stream)
        #expect(decoded.payload == frame.payload)
        #expect(decoded.flags == 1)
        #expect(try await reader.next() == nil)
    }

    @Test func rejectsAllPartialFramePrefixes() async {
        let bytes = HTTP2Frame(type: 0, flags: 0, stream: 1, payload: Data([1, 2, 3])).bytes
        for length in 1..<bytes.count {
            let reader = HTTP2FrameReader(connection: FragmentedHTTP2Input(Data(bytes.prefix(length)), fragment: 1))
            await #expect(throws: HTTP2Failure.self) { try await reader.next() }
        }
        let oversized = HTTP2FrameReader(connection: FragmentedHTTP2Input(Data([0, 64, 1, 0, 0, 0, 0, 0, 1]), fragment: 9))
        await #expect(throws: HTTP2Failure.self) { try await oversized.next() }
        let invalidPreface = HTTP2FrameReader(connection: FragmentedHTTP2Input(Data(repeating: 0, count: 24), fragment: 2))
        await #expect(throws: HTTP2Failure.self) { try await invalidPreface.preface() }
    }

    @Test func concurrentHeaderBlocksNeverInterleave() async throws {
        let output = YieldingHTTP2Output()
        let writer = HTTP2FrameWriter(connection: output)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for stream in stride(from: 1, through: 31, by: 2) {
                group.addTask {
                    try await writer.headers(Data(repeating: UInt8(stream), count: 32769), stream: stream, endStream: true)
                }
            }
            group.addTask { try await writer.send(.init(type: 6, flags: 1, stream: 0, payload: Data(repeating: 0, count: 8))) }
            try await group.waitForAll()
        }
        let frames = try decodeTestFrames(output.output.bytes)
        var current: Int?
        var lengths: [Int: Int] = [:]
        for frame in frames {
            if frame.type == 6 { #expect(current == nil); continue }
            if frame.type == 1 {
                #expect(current == nil)
                #expect(frame.flags & 1 == 1)
                current = frame.stream
            } else { #expect(frame.type == 9); #expect(frame.flags & 1 == 0) }
            #expect(frame.stream == current)
            #expect(frame.payload.allSatisfy { $0 == UInt8(frame.stream) })
            #expect(frame.payload.count <= 16384)
            lengths[frame.stream, default: 0] += frame.payload.count
            if frame.flags & 4 != 0 { current = nil }
        }
        #expect(current == nil)
        #expect(lengths.count == 16)
        #expect(lengths.values.allSatisfy { $0 == 32769 })
    }
}
