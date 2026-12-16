#if !hasFeature(Embedded)
import Foundation

/// A fixed concurrency limit keeps blocking filesystem calls off Swift's cooperative executor.
/// The queue is shared by resource probes and streamed file reads.
private let fileIOQueue: OperationQueue = {
    let queue = OperationQueue()
    queue.name = "WebPortingKit.fileIO"
    queue.maxConcurrentOperationCount = 4
    return queue
}()

func runBlockingFileIO<Result: Sendable>(_ work: @escaping @Sendable () throws -> Result) async throws -> Result {
    try await withCheckedThrowingContinuation { continuation in
        fileIOQueue.addOperation {
            continuation.resume(with: Swift.Result { try work() })
        }
    }
}
#endif
