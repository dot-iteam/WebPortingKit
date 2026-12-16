#if !hasFeature(Embedded)
import Foundation

public enum HTTPConnectionStreamError: Error, Sendable {
    case closed, concurrentRead, concurrentWrite, invalidReadSize, chunkTooLarge, invalidUpgrade
}

/// A live byte stream after HTTP/1.1 upgrade or HTTP/2 extended CONNECT. One read and one
/// write may run concurrently. Writes await transport backpressure. The server
/// closes this session when its endpoint returns, throws, or is cancelled.
/// On HTTP/2, other streams on the shared connection remain independent.
public actor HTTPConnectionStream: AsyncSequence {
    public typealias Element = HTTPBody
    public struct AsyncIterator: AsyncIteratorProtocol {
        let stream: HTTPConnectionStream
        public mutating func next() async throws -> HTTPBody? { try await stream.read() }
    }
    public nonisolated func makeAsyncIterator() -> AsyncIterator { AsyncIterator(stream: self) }

    public nonisolated let maximumReadChunkBytes: Int
    public nonisolated let maximumWriteChunkBytes: Int
    private let connection: any NativeConnection
    private let idleTimeoutSeconds: Int64
    private var buffered: Data
    private var eof: Bool
    private var closed = false
    private var reading = false
    private var writing = false
    private var idleTimer: Task<Void, Never>?
    private var idleGeneration: UInt64 = 0

    init(connection: any NativeConnection, buffered: NativeReceive, limits: HTTPServerLimits) {
        self.connection = connection
        self.buffered = buffered.bytes
        eof = buffered.isEOF
        maximumReadChunkBytes = Swift.min(limits.maximumQueuedBodyBytes, 64 * 1024)
        maximumWriteChunkBytes = limits.maximumResponseChunkBytes
        idleTimeoutSeconds = limits.connectionIdleTimeoutSeconds
    }

    func start() { refreshIdleDeadline() }

    /// Returns nil at peer EOF. A read may return fewer bytes than requested.
    public func read(maximumBytes: Int? = nil) async throws -> HTTPBody? {
        let size = maximumBytes ?? maximumReadChunkBytes
        guard size > 0, size <= maximumReadChunkBytes else { throw HTTPConnectionStreamError.invalidReadSize }
        guard !closed else { throw HTTPConnectionStreamError.closed }
        guard !reading else { throw HTTPConnectionStreamError.concurrentRead }
        reading = true
        defer { reading = false }
        do {
            return try await withTaskCancellationHandler {
                try Task.checkCancellation()
                if !buffered.isEmpty {
                    let result = Data(buffered.prefix(size))
                    buffered.removeFirst(result.count)
                    refreshIdleDeadline()
                    return HTTPBody(data: result)
                }
                if eof { return nil }
                let received = try await connection.receive(maximumBytes: size)
                try Task.checkCancellation()
                guard !closed else { throw HTTPConnectionStreamError.closed }
                guard received.bytes.count <= size, !received.bytes.isEmpty || received.isEOF else {
                    close()
                    throw NativeTransportError.invalidReceive
                }
                eof = received.isEOF
                if !received.bytes.isEmpty { refreshIdleDeadline() }
                return received.bytes.isEmpty ? nil : HTTPBody(data: received.bytes)
            } onCancel: { connection.close() }
        } catch {
            close()
            throw error
        }
    }

    /// Sends one bounded chunk. Concurrent writers are rejected rather than queued.
    public func write(_ body: HTTPBody) async throws {
        guard !closed else { throw HTTPConnectionStreamError.closed }
        guard !writing else { throw HTTPConnectionStreamError.concurrentWrite }
        guard body.count <= maximumWriteChunkBytes else { throw HTTPConnectionStreamError.chunkTooLarge }
        writing = true
        defer { writing = false }
        do {
            try await withTaskCancellationHandler {
                try Task.checkCancellation()
                try await connection.send(body.data)
                try Task.checkCancellation()
                guard !closed else { throw HTTPConnectionStreamError.closed }
                if !body.isEmpty { refreshIdleDeadline() }
            } onCancel: { connection.close() }
        } catch {
            close()
            throw error
        }
    }

    public func close() {
        guard !closed else { return }
        closed = true
        buffered = Data()
        idleTimer?.cancel()
        idleTimer = nil
        connection.close()
    }

    private func refreshIdleDeadline() {
        idleTimer?.cancel()
        idleGeneration &+= 1
        let generation = idleGeneration
        let seconds = idleTimeoutSeconds
        idleTimer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard !Task.isCancelled else { return }
            await self?.expireIdleDeadline(generation)
        }
    }

    private func expireIdleDeadline(_ generation: UInt64) {
        guard generation == idleGeneration else { return }
        close()
    }
}
#endif
