#if !hasFeature(Embedded)
import Foundation
#endif

/// Failures in body ownership, resource limits, or a producer's contract.
public enum HTTPBodyStreamError: Error, Sendable, Equatable {
    case invalidLimit
    case alreadyConsumed
    case concurrentRead
    case chunkTooLarge
    case emptyChunk
    case limitExceeded
    case bufferFull
    case notRegularFile
    case bodyNotFinished
}

#if !hasFeature(Embedded)
/// A single-consumer, pull-based body. Copies share consumption and cancellation.
/// Producers must return nonempty chunks no larger than the requested size, or nil at EOF.
/// No producer is called until a consumer asks for bytes. Producers must cooperate with cancellation.
public actor HTTPBodyStream: AsyncSequence {
    public typealias Element = HTTPBody
    public struct AsyncIterator: AsyncIteratorProtocol {
        private let stream: HTTPBodyStream
        private let identity = UUID()
        private let chunkLimit: Int?
        fileprivate init(_ stream: HTTPBodyStream, chunkLimit: Int? = nil) { self.stream = stream; self.chunkLimit = chunkLimit }
        public mutating func next() async throws -> HTTPBody? {
            try await stream.read(identity: identity, chunkLimit: chunkLimit)
        }
    }

    private let trailerSource: @Sendable () async throws -> HTTPHeaders
    private let maximumChunkSize: Int
    private var producer: (@Sendable (Int) async throws -> HTTPBody?)?
    private var cleanup: (@Sendable () async -> Void)?
    private var consumer: UUID?
    private var pending: Task<HTTPBody?, any Error>?
    private var ended = false
    private var failure: (any Error)?

    public init(
        maximumChunkSize: Int = 64 * 1024,
        next: @escaping @Sendable (Int) async throws -> HTTPBody?,
        onTermination: @escaping @Sendable () async -> Void = {},
        trailers: @escaping @Sendable () async throws -> HTTPHeaders = { .init() }
    ) throws {
        guard maximumChunkSize > 0 else { throw HTTPBodyStreamError.invalidLimit }
        self.trailerSource = trailers
        self.maximumChunkSize = maximumChunkSize
        self.producer = next
        self.cleanup = onTermination
    }

    public nonisolated func makeAsyncIterator() -> AsyncIterator { AsyncIterator(self) }

    /// A consumer may tighten the producer's chunk budget (for example a transport write limit).
    public nonisolated func makeAsyncIterator(maximumChunkSize: Int) -> AsyncIterator {
        AsyncIterator(self, chunkLimit: maximumChunkSize)
    }

    /// Collects once, checking the byte budget before each append. Never reserves the entire limit.
    public nonisolated func collect(upTo limit: Int) async throws -> HTTPBody {
        guard limit >= 0 else { throw HTTPBodyStreamError.invalidLimit }
        var result = HTTPBody()
        do {
            for try await chunk in self {
                guard chunk.count <= limit - result.count else { throw HTTPBodyStreamError.limitExceeded }
                result.append(chunk)
            }
            return result
        } catch {
            // A competing consumer must not cancel the legitimate owner.
            if let error = error as? HTTPBodyStreamError,
               error == .alreadyConsumed || error == .concurrentRead { throw error }
            await cancel()
            throw error
        }
    }

    /// Available after this stream reaches EOF. Consume the body before requesting trailers.
    public func trailers() async throws -> HTTPHeaders {
        if let failure { throw failure }
        guard ended else { throw HTTPBodyStreamError.bodyNotFinished }
        return try await trailerSource()
    }

    /// Idempotent termination. Cancels a pending producer and releases resources exactly once.
    public func cancel() async {
        guard !ended else { return }
        await finish(CancellationError())
    }

    private func finish(_ error: (any Error)? = nil) async {
        guard !ended else { return }
        ended = true
        failure = error
        pending?.cancel()
        producer = nil
        let release = cleanup
        cleanup = nil
        await release?()
    }

    private func read(identity: UUID, chunkLimit: Int?) async throws -> HTTPBody? {
        if let chunkLimit, chunkLimit <= 0 { throw HTTPBodyStreamError.invalidLimit }
        if let consumer, consumer != identity { throw HTTPBodyStreamError.alreadyConsumed }
        consumer = identity
        guard pending == nil else { throw HTTPBodyStreamError.concurrentRead }
        if Task.isCancelled { await cancel(); throw CancellationError() }
        if let failure { throw failure }
        guard !ended, let producer else { return nil }
        let size = Swift.min(maximumChunkSize, chunkLimit ?? maximumChunkSize)
        let task = Task { try await producer(size) }
        pending = task
        defer { pending = nil }
        do {
            let chunk = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
                Task { await self.cancel() }
            }
            try Task.checkCancellation()
            if let failure { throw failure }
            if let chunk {
                guard !chunk.isEmpty else { throw HTTPBodyStreamError.emptyChunk }
                guard chunk.count <= size else { throw HTTPBodyStreamError.chunkTooLarge }
                return chunk
            }
            await finish()
            return nil
        } catch {
            await finish(error)
            throw error
        }
    }

    /// A replayable value becomes a single-use stream. Each call creates an independent stream.
    public static func bytes(_ body: HTTPBody, chunkSize: Int = 64 * 1024) throws -> HTTPBodyStream {
        let source = HTTPBufferedBodySource(body)
        return try HTTPBodyStream(maximumChunkSize: chunkSize, next: { size in
            await source.read(upTo: size)
        })
    }
}

private actor HTTPBufferedBodySource {
    private var body: HTTPBody
    private var offset = 0
    init(_ body: HTTPBody) { self.body = body }
    func read(upTo count: Int) -> HTTPBody? {
        guard offset < body.count else { body = HTTPBody(); return nil }
        let end = offset + min(count, body.count - offset)
        // Normalize indices for Data values that originated as slices.
        let start = body.data.startIndex + offset
        let data = body.data.subdata(in: start..<(body.data.startIndex + end))
        offset = end
        return HTTPBody(data: data)
    }
}
#endif
