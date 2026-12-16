#if !hasFeature(Embedded)
import Foundation

/// Owns the request decoder and its bounded unread fragment. Only one body consumer is allowed.
actor NativeRequestReader {
    private let connection: any NativeConnection
    private var decoder: HTTP1RequestDecoder
    private var input = Data()
    private var cursor = 0
    private var eof = false
    private var reading = false
    private var detached = false
    private var ended = false
    private var failure: (any Error)?
    private var trailers = HTTPHeaders()
    private var remainder = Data()
    private let readSize: Int

    init(connection: any NativeConnection, limits: HTTPServerLimits) throws {
        self.connection = connection
        readSize = min(limits.maximumQueuedBodyBytes, 64 * 1024)
        decoder = try HTTP1RequestDecoder(limits: .init(
            maximumHeadBytes: limits.maximumHeaderBytes, maximumHeaderCount: limits.maximumHeaderCount,
            maximumBodyBytes: limits.maximumRequestBodyBytes, maximumBodyChunkBytes: readSize))
    }

    func readHead() async throws -> (HTTPRequestHead, HTTP1RequestDecoder.Framing)? {
        guard !detached else { throw NativeTransportError.closed }
        guard !reading else { throw NativeTransportError.concurrentOperation }
        reading = true
        defer { reading = false }
        guard let event = try await next() else { return nil }
        guard case .head(let head, let framing) = event else { throw NativeTransportError.invalidReceive }
        return (head, framing)
    }

    func prepareNextRequest() -> Bool {
        guard !detached, ended, remainder.isEmpty, !reading, failure == nil else { return false }
        ended = false
        trailers = HTTPHeaders()
        return true
    }

    func setBodyLimit(_ value: Int) throws { try decoder.constrainBody(to: value) }

    func readBody(upTo size: Int) async throws -> HTTPBody? {
        do { return try await readBodyPart(upTo: size) }
        catch {
            failure = error
            if case HTTP1RequestDecoder.Failure.bodyTooLarge = error { throw HTTPBodyStreamError.limitExceeded }
            throw error
        }
    }

    func checkFailure() throws { if let failure { throw failure } }

    /// Transfers bytes read beyond the completed HTTP request exactly once.
    func detachForUpgrade() throws -> NativeReceive {
        guard !detached, ended, !reading, remainder.isEmpty, failure == nil else {
            throw HTTPConnectionStreamError.invalidUpgrade
        }
        detached = true
        let bytes = Data(input.dropFirst(cursor))
        input = Data()
        cursor = 0
        return NativeReceive(bytes: bytes, isEOF: eof)
    }

    private func readBodyPart(upTo size: Int) async throws -> HTTPBody? {
        guard !detached else { throw NativeTransportError.closed }
        guard !reading else { throw NativeTransportError.concurrentOperation }
        reading = true
        defer { reading = false }
        if !remainder.isEmpty { return takeRemainder(upTo: size) }
        if ended { return nil }
        guard let event = try await next() else { throw HTTP1RequestDecoder.Failure.unexpectedEOF }
        switch event {
        case .body(let body):
            remainder = body.data
            return takeRemainder(upTo: size)
        case .end(let fields):
            ended = true
            trailers = fields
            return nil
        case .head: throw NativeTransportError.invalidReceive
        }
    }

    func receivedTrailers() throws -> HTTPHeaders {
        guard ended else { throw HTTPBodyStreamError.bodyNotFinished }
        return trailers
    }

    private func takeRemainder(upTo size: Int) -> HTTPBody {
        let count = min(size, remainder.count)
        let result = Data(remainder.prefix(count))
        remainder.removeFirst(count)
        return HTTPBody(data: result)
    }

    private func next() async throws -> HTTP1RequestDecoder.Event? {
        while true {
            try Task.checkCancellation()
            if let event = try decoder.next(in: input, cursor: &cursor) { return event }
            if eof { try decoder.finish(); return nil }
            let received = try await connection.receive(maximumBytes: readSize)
            guard received.bytes.count <= readSize, !received.bytes.isEmpty || received.isEOF else {
                throw NativeTransportError.invalidReceive
            }
            input = received.bytes
            cursor = 0
            eof = received.isEOF
        }
    }
}
#endif
