import Foundation
import Testing
@testable import WebPortingKit

private actor LiveTestTransport: NativeConnection {
    nonisolated let wire = NativeWireConnection()
    var readStarted = false
    var writeStarted = false
    var blockWrites = false
    var writer: CheckedContinuation<Void, Never>?
    func receive(maximumBytes: Int) async throws -> NativeReceive {
        readStarted = true
        return try await wire.receive(maximumBytes: maximumBytes)
    }
    func send(_ data: Data) async throws {
        writeStarted = true
        if blockWrites { await withCheckedContinuation { writer = $0 } }
        try wire.send(data)
    }
    func holdWrites() { blockWrites = true }
    func releaseWrite() { writer?.resume(); writer = nil }
    nonisolated func close() {
        wire.close()
        Task { await releaseWrite() }
    }
}

@Suite("Live connection stream lifecycle", .timeLimit(.minutes(1)))
struct HTTPConnectionStreamTests {
    private func makeStream(_ wire: any NativeConnection, buffered: Data = Data(), eof: Bool = false,
                            limits: HTTPServerLimits = .init()) -> HTTPConnectionStream {
        HTTPConnectionStream(connection: wire, buffered: NativeReceive(bytes: buffered, isEOF: eof), limits: limits)
    }

    private func waitForIO(_ wire: LiveTestTransport, writing: Bool = false) async throws {
        for _ in 0..<1000 {
            if writing ? await wire.writeStarted : await wire.readStarted { return }
            try await Task.sleep(for: .milliseconds(1))
        }
        Issue.record("Transport operation did not start")
        throw HTTPConnectionStreamError.closed
    }

    @Test func bufferedSequenceThenEOFAndBounds() async throws {
        let wire = NativeWireConnection()
        var limits = HTTPServerLimits()
        limits.maximumQueuedBodyBytes = 2
        limits.maximumResponseChunkBytes = 2
        let stream = makeStream(wire, buffered: Data([1, 2, 3]), eof: true, limits: limits)
        await #expect(throws: HTTPConnectionStreamError.self) { try await stream.read(maximumBytes: 0) }
        await #expect(throws: HTTPConnectionStreamError.self) { try await stream.read(maximumBytes: 3) }
        await #expect(throws: HTTPConnectionStreamError.self) { try await stream.write(HTTPBody(data: Data([1, 2, 3]))) }
        var chunks: [Data] = []
        for try await body in stream { chunks.append(body.data) }
        #expect(chunks == [Data([1, 2]), Data([3])])
        try await stream.write(HTTPBody(data: Data([4, 5])))
        #expect(wire.bytes == Data([4, 5]))
        await stream.close()
        await stream.close()
        await #expect(throws: HTTPConnectionStreamError.self) { try await stream.read() }
        await #expect(throws: HTTPConnectionStreamError.self) { try await stream.write(HTTPBody()) }
    }

    @Test func readAndWriteOverlapButSecondReaderIsRejected() async throws {
        let wire = LiveTestTransport()
        let stream = makeStream(wire)
        let reading = Task { try await stream.read() }
        try await waitForIO(wire)
        await #expect(throws: HTTPConnectionStreamError.self) { try await stream.read() }
        try await stream.write(HTTPBody(data: Data([7])))
        #expect(wire.wire.bytes == Data([7]))
        wire.wire.feed(Data([9]))
        #expect(try await reading.value?.data == Data([9]))
        await stream.close()
    }

    @Test func secondWriterIsRejectedAndWriteAwaitsTransport() async throws {
        let wire = LiveTestTransport()
        await wire.holdWrites()
        let stream = makeStream(wire)
        let writing = Task { try await stream.write(HTTPBody(data: Data([7]))) }
        try await waitForIO(wire, writing: true)
        #expect(wire.wire.bytes.isEmpty)
        await #expect(throws: HTTPConnectionStreamError.self) { try await stream.write(HTTPBody(data: Data([8]))) }
        await wire.releaseWrite()
        try await writing.value
        #expect(wire.wire.bytes == Data([7]))
        await stream.close()
    }

    @Test func cancellationClosesPendingRead() async throws {
        let wire = LiveTestTransport()
        let stream = makeStream(wire)
        let reading = Task { try await stream.read() }
        try await waitForIO(wire)
        reading.cancel()
        await #expect(throws: CancellationError.self) { try await reading.value }
        #expect(wire.wire.isClosed)
        await #expect(throws: HTTPConnectionStreamError.self) { try await stream.read() }
    }

    @Test func idleTimeoutClosesPendingRead() async throws {
        let wire = NativeWireConnection()
        var limits = HTTPServerLimits()
        limits.connectionIdleTimeoutSeconds = 1
        let stream = makeStream(wire, limits: limits)
        await stream.start()
        await #expect(throws: HTTPConnectionStreamError.self) { try await stream.read() }
        #expect(wire.isClosed)
    }

    @Test func serverShutdownClosesLiveSession() async throws {
        let wire = LiveTestTransport()
        let control = NativeConnectionControl()
        #expect(control.beginRequest())
        let upgrade = HTTPConnectionUpgrade(protocolName: "echo") { stream in _ = try await stream.read() }
        let session = Task {
            try await NativeConnectionUpgrade.run(upgrade, connection: wire,
                buffered: NativeReceive(bytes: Data(), isEOF: false), limits: .init(), control: control)
        }
        try await waitForIO(wire)
        #expect(!control.drain())
        await #expect(throws: HTTPConnectionStreamError.self) { try await session.value }
        #expect(wire.wire.isClosed)
    }

    private struct EOFTransport: NativeConnection {
        let wire = NativeWireConnection()
        func receive(maximumBytes: Int) async throws -> NativeReceive { NativeReceive(bytes: Data(), isEOF: true) }
        func send(_ bytes: Data) async throws { try wire.send(bytes) }
        func close() { wire.close() }
    }

    @Test func repeatedEOFDoesNotExtendIdleDeadline() async throws {
        let wire = EOFTransport()
        var limits = HTTPServerLimits()
        limits.connectionIdleTimeoutSeconds = 1
        let stream = makeStream(wire, limits: limits)
        await stream.start()
        try await Task.sleep(for: .milliseconds(700))
        #expect(try await stream.read() == nil)
        #expect(try await stream.read() == nil)
        try await Task.sleep(for: .milliseconds(500))
        #expect(wire.wire.isClosed)
        await stream.close()
    }

}
