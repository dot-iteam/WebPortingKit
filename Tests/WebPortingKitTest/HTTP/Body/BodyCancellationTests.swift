import Foundation
import Testing
@testable import WebPortingKit

@Suite("Pending body cancellation", .timeLimit(.minutes(1)))
struct BodyCancellationTests {
    actor Observation {
        var entered = false
        var terminations = 0
        func enter() { entered = true }
        func terminate() { terminations += 1 }
    }
    @Test func cancellingReaderTerminatesProducerExactlyOnce() async throws {
        let observation = Observation()
        let stream = try HTTPBodyStream(maximumChunkSize: 16, next: { _ in
            await observation.enter()
            try await Task.sleep(for: .seconds(60))
            return nil
        }, onTermination: { await observation.terminate() })
        let read = Task { try await stream.collect(upTo: 16) }
        for _ in 0..<300 {
            if await observation.entered { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        read.cancel()
        await #expect(throws: CancellationError.self) { try await read.value }
        await stream.cancel()
        #expect(await observation.terminations == 1)
    }

    @Test func pipeCancellationUnblocksPendingRead() async throws {
        let observation = Observation()
        let pipe = HTTPBodyPipe(byteLimit: 16, chunkLimit: 2, totalLimit: 32, demand: {
            Task { await observation.enter() }
        })
        let read = Task { try await pipe.read(upTo: 16) }
        for _ in 0..<300 {
            if await observation.entered { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        read.cancel()
        await #expect(throws: CancellationError.self) { try await read.value }
        #expect(throws: CancellationError.self) { try pipe.offer(HTTPBody(string: "late")) }
        #expect(throws: CancellationError.self) { try pipe.trailers() }
    }
}
