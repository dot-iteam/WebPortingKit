#if !hasFeature(Embedded)
import Foundation

/// Bounded bridge from a synchronous transport callback to one asynchronous reader.
/// All state is protected by the lock; continuations and transport callbacks run outside it.
final class HTTPBodyPipe: @unchecked Sendable {
    private let lock = NSLock()
    private var queue: [HTTPBody] = []
    private var firstChunkOffset = 0
    private var queuedBytes = 0
    private var receivedBytes = 0
    private var ended = false
    private var finalTrailers = HTTPHeaders()
    private var failure: (any Error)?
    private var waiter: (Int, CheckedContinuation<HTTPBody?, any Error>)?
    private let byteLimit: Int
    private let chunkLimit: Int
    private let totalLimit: Int
    private let consumed: @Sendable (Int) -> Void
    private let demand: @Sendable () -> Void

    init(byteLimit: Int, chunkLimit: Int, totalLimit: Int, consumed: @escaping @Sendable (Int) -> Void = { _ in }, demand: @escaping @Sendable () -> Void) {
        self.byteLimit = byteLimit
        self.chunkLimit = chunkLimit
        self.totalLimit = totalLimit
        self.demand = demand
        self.consumed = consumed
    }

    func offer(_ body: HTTPBody) throws {
        guard !body.isEmpty else { return }
        var resume: CheckedContinuation<HTTPBody?, any Error>?
        var result: HTTPBody?
        try lock.withLock {
            if let failure { throw failure }
            guard !ended else { throw CancellationError() }
            guard body.count <= totalLimit - receivedBytes else { throw HTTPBodyStreamError.limitExceeded }
            guard body.count <= byteLimit - queuedBytes, queue.count < chunkLimit else { throw HTTPBodyStreamError.bufferFull }
            receivedBytes += body.count
            queue.append(body)
            queuedBytes += body.count
            if let (size, continuation) = waiter {
                waiter = nil
                resume = continuation
                result = take(size)
            }
        }
        resume?.resume(returning: result)
    }

    func finish(_ error: (any Error)? = nil, trailers: HTTPHeaders = .init()) {
        var resume: CheckedContinuation<HTTPBody?, any Error>?
        lock.withLock {
            // A late cancellation may discard unread bytes, but cannot change
            // an observed EOF or replace the original transport failure.
            if ended && (error == nil || queue.isEmpty) { return }
            ended = true
            if error == nil { finalTrailers = trailers }
            if let error {
                failure = error
                queue.removeAll(keepingCapacity: false)
                firstChunkOffset = 0
                queuedBytes = 0
            }
            resume = waiter?.1
            waiter = nil
        }
        if let error { resume?.resume(throwing: error) }
        else { resume?.resume(returning: nil) }
    }

    func cancel() {
        finish(CancellationError())
    }

    func trailers() throws -> HTTPHeaders {
        try lock.withLock {
            if let failure { throw failure }
            guard ended, queue.isEmpty else { throw HTTPBodyStreamError.bodyNotFinished }
            return finalTrailers
        }
    }

    func read(upTo size: Int) async throws -> HTTPBody? {
        guard size > 0 else { throw HTTPBodyStreamError.invalidLimit }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let value = try await withCheckedThrowingContinuation { continuation in
                var immediate: Result<HTTPBody?, any Error>?
                lock.withLock {
                    if let failure { immediate = .failure(failure) }
                    else if !queue.isEmpty { immediate = .success(take(size)) }
                    else if ended { immediate = .success(nil) }
                    else if waiter != nil { immediate = .failure(HTTPBodyStreamError.concurrentRead) }
                    else { waiter = (size, continuation) }
                }
                if let immediate { continuation.resume(with: immediate) }
                else { demand() }
            }
            if let value { consumed(value.count) }
            try Task.checkCancellation()
            return value
        } onCancel: { self.cancel() }
    }

    private func take(_ size: Int) -> HTTPBody {
        let first = queue[0]
        let remaining = first.count - firstChunkOffset
        let count = min(size, remaining)
        queuedBytes -= count
        let offset = firstChunkOffset
        if count == remaining {
            queue.removeFirst()
            firstChunkOffset = 0
            if offset == 0 { return first }
        } else {
            firstChunkOffset += count
        }
        // Copy only the requested bytes. Recopying the tail on every short
        // read makes draining one large chunk quadratic.
        let start = first.data.startIndex + offset
        return HTTPBody(data: first.data.subdata(in: start..<(start + count)))
    }
}
#endif
