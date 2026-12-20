import Foundation
import Testing
@testable import WebPortingKit
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

@Suite("Bounded streaming foundations")
struct StreamingFoundationTests {
    actor Producer {
        var calls = 0
        var cleanups = 0
        func next(_ size: Int) -> HTTPBody? {
            calls += 1
            return calls <= 3 ? HTTPBody(bytes: [UInt8(calls)]) : nil
        }
        func cleanup() { cleanups += 1 }
    }

    @Test func pullsOnlyOnDemandAndCleansUpOnce() async throws {
        let producer = Producer()
        let stream = try HTTPBodyStream(maximumChunkSize: 1, next: { await producer.next($0) },
                                        onTermination: { await producer.cleanup() })
        #expect(await producer.calls == 0)
        let result = try await stream.collect(upTo: 3)
        #expect(result.data == Data([1, 2, 3]))
        #expect(await producer.calls == 4)
        #expect(await producer.cleanups == 1)
        await stream.cancel()
        #expect(await producer.cleanups == 1)
        await #expect(throws: HTTPBodyStreamError.alreadyConsumed) { try await stream.collect(upTo: 3) }
    }

    @Test func collectionAndProducerLimits() async throws {
        let producer = Producer()
        let stream = try HTTPBodyStream(maximumChunkSize: 1, next: { await producer.next($0) },
                                        onTermination: { await producer.cleanup() })
        await #expect(throws: HTTPBodyStreamError.limitExceeded) { try await stream.collect(upTo: 2) }
        #expect(await producer.calls == 3)
        #expect(await producer.cleanups == 1)
        let oversized = try HTTPBodyStream(maximumChunkSize: 1, next: { _ in HTTPBody(string: "xx") })
        await #expect(throws: HTTPBodyStreamError.chunkTooLarge) { try await oversized.collect(upTo: 100) }
        let empty = try HTTPBodyStream(next: { _ in HTTPBody() })
        await #expect(throws: HTTPBodyStreamError.emptyChunk) { try await empty.collect(upTo: 0) }
        let zero = try HTTPBodyStream.bytes(HTTPBody())
        #expect(try await zero.collect(upTo: 0).isEmpty)
        #expect(throws: HTTPBodyStreamError.invalidLimit) { try HTTPBodyStream(maximumChunkSize: 0, next: { _ in nil }) }
    }

    @Test func competingReaderCannotStealOrCancelBytes() async throws {
        let stream = try HTTPBodyStream.bytes(HTTPBody(string: "abc"), chunkSize: 1)
        var first = stream.makeAsyncIterator()
        var second = stream.makeAsyncIterator()
        let a = try await first.next()
        #expect(a?.data == Data("a".utf8))
        await #expect(throws: HTTPBodyStreamError.alreadyConsumed) { try await second.next() }
        let b = try await first.next()
        #expect(b?.data == Data("b".utf8))
        let c = try await first.next()
        #expect(c?.data == Data("c".utf8))
        let end = try await first.next()
        #expect(end == nil)
    }

    @Test func cancellationReleasesPendingRead() async throws {
        let pipe = HTTPBodyPipe(byteLimit: 4, chunkLimit: 2, totalLimit: 8, demand: {})
        let producer = Producer()
        let stream = try HTTPBodyStream(maximumChunkSize: 4, next: { try await pipe.read(upTo: $0) },
            onTermination: { pipe.cancel(); await producer.cleanup() })
        let task = Task { try await stream.collect(upTo: 8) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        await stream.cancel()
        #expect(await producer.cleanups == 1)
    }

    @Test func boundedPipeHonorsByteChunkAndTotalBudgets() async throws {
        let pipe = HTTPBodyPipe(byteLimit: 4, chunkLimit: 2, totalLimit: 5, demand: {})
        try pipe.offer(HTTPBody(string: "ab"))
        try pipe.offer(HTTPBody(string: "cd"))
        #expect(throws: HTTPBodyStreamError.bufferFull) { try pipe.offer(HTTPBody(string: "e")) }
        #expect(try await pipe.read(upTo: 1)?.data == Data("a".utf8))
        #expect(try await pipe.read(upTo: 4)?.data == Data("b".utf8))
        try pipe.offer(HTTPBody(string: "e"))
        #expect(throws: HTTPBodyStreamError.limitExceeded) { try pipe.offer(HTTPBody(string: "f")) }
        pipe.finish(trailers: ["checksum": "ok"])
        #expect(try await pipe.read(upTo: 4)?.data == Data("cd".utf8))
        #expect(try await pipe.read(upTo: 4)?.data == Data("e".utf8))
        #expect(try await pipe.read(upTo: 4) == nil)
        #expect(try pipe.trailers().first(name: "checksum") == "ok")
        let chunks = HTTPBodyPipe(byteLimit: 100, chunkLimit: 1, totalLimit: 100, demand: {})
        try chunks.offer(HTTPBody(string: "a"))
        #expect(throws: HTTPBodyStreamError.bufferFull) { try chunks.offer(HTTPBody(string: "b")) }
    }

    @Test func shortReadsPreserveOffsetsBudgetsAndTrailers() async throws {
        let pipe = HTTPBodyPipe(byteLimit: 64, chunkLimit: 2, totalLimit: 66, demand: {})
        try pipe.offer(HTTPBody(data: Data(0...64).dropFirst()))
        for size in [0, -1] {
            await #expect(throws: HTTPBodyStreamError.invalidLimit) { try await pipe.read(upTo: size) }
        }
        for byte in UInt8(1)...62 {
            #expect(try await pipe.read(upTo: 1)?.bytes == [byte])
        }
        try pipe.offer(HTTPBody(bytes: [65, 66]))
        pipe.finish(trailers: ["checksum": "ok"])
        #expect(throws: HTTPBodyStreamError.bodyNotFinished) { try pipe.trailers() }
        #expect(try await pipe.read(upTo: .max)?.bytes == [63, 64])
        #expect(try await pipe.read(upTo: .max)?.bytes == [65, 66])
        pipe.cancel()
        #expect(try await pipe.read(upTo: 1) == nil)
        #expect(try pipe.trailers().first(name: "checksum") == "ok")
    }

    @Test func lateCancellationPreservesFailureAndDiscardsUnreadBytes() async throws {
        let failed = HTTPBodyPipe(byteLimit: 4, chunkLimit: 1, totalLimit: 4, demand: {})
        failed.finish(HTTPBodyStreamError.limitExceeded)
        failed.finish(CancellationError())
        await #expect(throws: HTTPBodyStreamError.limitExceeded) { try await failed.read(upTo: 1) }

        let pending = HTTPBodyPipe(byteLimit: 4, chunkLimit: 1, totalLimit: 4, demand: {})
        try pending.offer(HTTPBody(string: "ab"))
        pending.finish()
        _ = try await pending.read(upTo: 1)
        pending.cancel()
        await #expect(throws: CancellationError.self) { try await pending.read(upTo: 1) }
    }

    @Test func fileStreamIsBoundedAndRejectsSpecialFiles() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("data")
        try Data((0..<255).map(UInt8.init)).write(to: url)
        let stream = try await HTTPBodyStream.file(at: url, chunkSize: 7)
        var bytes = Data()
        for try await chunk in stream {
            #expect(chunk.count <= 7)
            bytes.append(chunk.data)
        }
        #expect(bytes.count == 255)
        #if !os(Windows)
        let fifo = directory.appendingPathComponent("pipe")
        #expect(mkfifo(fifo.path, 0o600) == 0)
        await #expect(throws: HTTPBodyStreamError.notRegularFile) { try await HTTPBodyStream.file(at: fifo) }
        #endif
        await #expect(throws: HTTPBodyStreamError.notRegularFile) { try await HTTPBodyStream.file(at: directory) }
    }

    @Test func framingForStreamsAndSuppressedBodies() async throws {
        let producer = Producer()
        let stream = try HTTPBodyStream(next: { await producer.next($0) }, onTermination: { await producer.cleanup() })
        var response = HTTPResponse(headers: ["content-length": "999"], stream: stream)
        prepareHTTPResponse(&response, method: .GET, version: .http1_1)
        #expect(response.headers.first(name: "content-length") == nil)
        #expect(response.headers.first(name: "transfer-encoding") == "chunked")
        #expect(await producer.calls == 0)
        var app = HTTPApplication()
        app.handler.method(method: .HEAD, path: [], route: { _ -> HTTPResponse in HTTPResponse(stream: stream) })
        let head = await HTTPExchange(app: app, maximumBodySize: 10).respond(to: .init(method: .HEAD, uri: "/"), body: nil, trailers: nil)
        #expect(head?.bodyStream == nil)
        #expect(await producer.calls == 0)
        #expect(await producer.cleanups == 1)
    }

    @Test func lifecycleRejectsInvalidTransitionsAndDrains() {
        var state = HTTPConnectionLifecycle()
        let invalidResponse = state.beginResponse()
        #expect(!invalidResponse)
        let request = state.beginRequest()
        #expect(request)
        let duplicate = state.beginRequest()
        #expect(!duplicate)
        let idleDrain = state.drain()
        #expect(!idleDrain)
        let response = state.beginResponse()
        #expect(response)
        let reuse = state.finishResponse()
        #expect(!reuse)
        #expect(state.phase == .closed)
        let afterClose = state.beginRequest()
        #expect(!afterClose)
        state.close()
        #expect(state.phase == .closed)
    }

    @Test func limitValidationAndHeaderAccounting() throws {
        var limits = HTTPServerLimits()
        limits.maximumHeaderBytes = 8
        #expect(limits.accepts(["a": "123"]))
        #expect(!limits.accepts(["a": "1234"]))
        #expect(!limits.accepts(["a": "123"], target: "/"))
        limits.requestTimeoutSeconds = Int64.max
        #expect(throws: HTTPServerError.self) { try limits.validate() }
    }
}

extension StreamingFoundationTests {
    @Test func consumerCanTightenChunkBudget() async throws {
        let stream = try HTTPBodyStream.bytes(HTTPBody(string: "abcdefgh"), chunkSize: 64)
        var iterator = stream.makeAsyncIterator(maximumChunkSize: 3)
        var sizes: [Int] = []
        while let chunk = try await iterator.next() { sizes.append(chunk.count) }
        #expect(sizes == [3, 3, 2])
    }

    @Test func boundedFormDecodingPropagatesCollectionFailure() async throws {
        struct Form: Decodable { let name: String }
        let stream = try HTTPBodyStream.bytes(HTTPBody(string: "name=hello"), chunkSize: 2)
        let request = HTTPRequest(url: try #require(URL(string: "/")), method: .POST,
                                  headers: ["content-type": "application/x-www-form-urlencoded"], bodyStream: stream)
        await #expect(throws: HTTPBodyStreamError.limitExceeded) { try await request.getForm(Form.self, upTo: 3) }
    }

    @Test func producerFailureIsTerminalAndCleansUp() async throws {
        let producer = Producer()
        let stream = try HTTPBodyStream(next: { _ in throw RouteError.failed }, onTermination: { await producer.cleanup() })
        await #expect(throws: RouteError.self) { try await stream.collect(upTo: 10) }
        #expect(await producer.cleanups == 1)
        await stream.cancel()
        #expect(await producer.cleanups == 1)
    }

    @Test func trailersRequireSuccessfulEOF() async throws {
        let stream = try HTTPBodyStream.bytes(HTTPBody(string: "abc"))
        await #expect(throws: HTTPBodyStreamError.bodyNotFinished) { try await stream.trailers() }
        _ = try await stream.collect(upTo: 3)
        #expect(try await stream.trailers().isEmpty)
    }
}
