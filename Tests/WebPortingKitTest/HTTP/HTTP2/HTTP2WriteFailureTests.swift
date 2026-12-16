import Foundation
import Testing
@testable import WebPortingKit

private final class PartialHTTP2Output: NativeConnection, @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    private var closed = false
    let failOn: Int
    init(failOn: Int) { self.failOn = failOn }
    func receive(maximumBytes: Int) async throws -> NativeReceive { throw NativeTransportError.closed }
    func send(_ bytes: Data) async throws {
        try lock.withLock {
            calls += 1
            if calls == failOn { throw NativeTransportError.system(5) }
        }
    }
    func close() { lock.withLock { closed = true } }
    var isClosed: Bool { lock.withLock { closed } }
}

@Suite("HTTP/2 partial output failures")
struct HTTP2WriteFailureTests {
    @Test(arguments: [1, 2])
    func incompleteHeaderBlockClosesConnection(_ failingWrite: Int) async {
        let output = PartialHTTP2Output(failOn: failingWrite)
        let writer = HTTP2FrameWriter(connection: output)
        await #expect(throws: NativeTransportError.self) {
            try await writer.headers(Data(repeating: 1, count: 32769), stream: 1, endStream: true)
        }
        #expect(output.isClosed)
    }

    @Test func incompleteFrameClosesConnection() async {
        let output = PartialHTTP2Output(failOn: 1)
        let writer = HTTP2FrameWriter(connection: output)
        await #expect(throws: NativeTransportError.self) {
            try await writer.send(.init(type: 0, flags: 0, stream: 1, payload: Data([1])))
        }
        #expect(output.isClosed)
    }
}
