#if !hasFeature(Embedded)
import Foundation
extension HTTPBodyStream {
    /// Opens a regular file once and reads it in bounded chunks off the cooperative executor.
    /// FIFOs/devices are rejected without a blocking open. The descriptor closes on EOF/cancellation.
    public static func file(at url: URL, chunkSize: Int = 64 * 1024) async throws -> HTTPBodyStream {
        guard chunkSize > 0, url.isFileURL else { throw HTTPBodyStreamError.invalidLimit }
        try Task.checkCancellation()
        let source = try await runBlockingFileIO { try HTTPFileBodySource(url: url) }
        if Task.isCancelled {
            source.close()
            throw CancellationError()
        }
        return try file(source: source, chunkSize: chunkSize)
    }

    static func file(source: HTTPFileBodySource, chunkSize: Int = 64 * 1024) throws -> HTTPBodyStream {
        try HTTPBodyStream(maximumChunkSize: chunkSize, next: { size in
            try Task.checkCancellation()
            return try await runBlockingFileIO { try source.read(upTo: size) }
        }, onTermination: {
            // Closing is serialized with any in-flight read, including a cancelled read.
            _ = try? await runBlockingFileIO { source.close() }
        })
    }
}
#endif
