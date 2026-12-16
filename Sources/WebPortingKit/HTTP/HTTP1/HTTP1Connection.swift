import _Concurrency

#if hasFeature(Embedded) && !os(Linux) && !os(Windows)
#error("WebPortingKit supports Embedded Swift on Linux and Windows.")
#endif

/// A connected HTTP/1 byte stream supplied by the application.
public protocol HTTP1Transport: Sendable {
    /// Read between one and the requested number of bytes. Return nil at EOF.
    func read(maximumBytes: Int) async throws -> HTTPBody?
    /// Write all of the supplied bytes, or throw an error.
    func write(_ bytes: HTTPBody) async throws
    func close() async
}

public struct HTTP1Request: Sendable {
    public let head: HTTPRequestHead
    public let body: HTTPBody
    public let trailers: HTTPHeaders
}

public enum HTTP1Connection {
    public enum Failure: Error {
        case readLimitExceeded
        case cancelled
        case emptyRead
        case unsupportedResponse
    }

    /// Serve one HTTP/1.0 or HTTP/1.1 request and await transport closure on every exit.
    /// The handler returns a buffered response. Handler, framing and transport errors propagate to the caller.
    public static func serve(
        _ transport: any HTTP1Transport,
        maximumBodyBytes: Int = 64 * 1024,
        handler: @Sendable (HTTP1Request) async throws -> HTTPResponse
    ) async throws {
        try await serveBuffered(transport, maximumBodyBytes: maximumBodyBytes) {
            try await handler($0)
        }
    }

    /// Application-level behavior is kept out of the wire decoder and the
    /// public caller-supplied transport API.
    struct ApplicationPolicy: Sendable {
        let limits: HTTPServerLimits
        let routeLimit: @Sendable (HTTPRequestHead) -> Int?
        let beginBody: @Sendable () async -> Bool
        let finishRejection: @Sendable () -> Void
    }

    static func serveBuffered(
        _ transport: any HTTP1Transport,
        maximumBodyBytes: Int = 64 * 1024,
        policy: ApplicationPolicy? = nil,
        handler: @Sendable (HTTP1Request) async throws -> HTTPResponse?
    ) async throws {
        defer {
            if #available(macOS 27, iOS 27, tvOS 27, watchOS 27, visionOS 27, *) {
                await withTaskCancellationShield { await transport.close() }
            } else {
                await Task { await transport.close() }.value
            }
        }

        let limits = policy?.limits ?? HTTPServerLimits()
        let decoderLimits = HTTP1RequestDecoder.Limits(
            maximumHeadBytes: limits.maximumHeaderBytes,
            maximumHeaderCount: limits.maximumHeaderCount,
            maximumBodyBytes: policy?.limits.maximumRequestBodyBytes ?? maximumBodyBytes
        )
        var decoder = try HTTP1RequestDecoder(limits: decoderLimits)
        let request: HTTP1Request
        do {
            // Transport errors and cancellation must never be reported as client input errors.
            guard let input = try await readRequest(transport, decoder: &decoder, policy: policy) else { return }
            request = input
        } catch let error as HTTP1RequestDecoder.Failure {
            guard let policy else { throw error }
            let status: HTTPResponseStatus
            switch error {
            case .bodyTooLarge: status = .payloadTooLarge
            case .headTooLarge, .tooManyHeaders: status = .requestHeaderFieldsTooLarge
            default: status = .badRequest
            }
            try await write(.init(status: status), request: decoder.head, to: transport, limits: limits)
            policy.finishRejection()
            return
        }
        guard var response = try await handler(request) else { return }
        if let policy {
            prepareHTTPResponse(&response, method: request.head.method, version: request.head.version)
            if (response.body?.count ?? 0) > policy.limits.maximumResponseBodyBytes {
                response = HTTPResponse(status: .internalServerError)
            }
        }
        try await write(response, request: request.head, to: transport, limits: limits, prepared: policy != nil)
    }

    private static func readRequest(
        _ transport: any HTTP1Transport, decoder: inout HTTP1RequestDecoder, policy: ApplicationPolicy?
    ) async throws -> HTTP1Request? {
        var head: HTTPRequestHead?
        var body = HTTPBody()
        let maximumReadBytes = 4096
        while true {
            guard !Task.isCancelled else { throw Failure.cancelled }
            let input = try await transport.read(maximumBytes: maximumReadBytes)
            guard !Task.isCancelled else { throw Failure.cancelled }
            guard let input else {
                try decoder.finish()
                return nil
            }
            guard input.count <= maximumReadBytes else { throw Failure.readLimitExceeded }
            guard !input.isEmpty else { throw Failure.emptyRead }

            var cursor = 0
            while let event = try decoder.next(in: input.storage, cursor: &cursor) {
                switch event {
                case .head(var requestHead, _):
                    if policy != nil {
                        do { try requestHead.normalizeRequestTarget() }
                        catch { throw HTTP1RequestDecoder.Failure.invalidRequestTarget }
                    }
                    if requestHead.headers.contains(name: "expect") || (policy != nil && requestHead.method == .CONNECT) {
                        let status: HTTPResponseStatus = requestHead.headers.contains(name: "expect") ? .expectationFailed : .notImplemented
                        try await write(.init(status: status), request: requestHead, to: transport,
                                        limits: policy?.limits ?? .init())
                        policy?.finishRejection()
                        return nil
                    }
                    if let policy {
                        guard await policy.beginBody() else { return nil }
                        if let limit = policy.routeLimit(requestHead) { try decoder.constrainBody(to: limit) }
                    }
                    head = requestHead
                case .body(let chunk):
                    body.append(chunk)
                case .end(let trailers):
                    guard let head else { throw HTTP1RequestDecoder.Failure.decoderFailed }
                    return HTTP1Request(head: head, body: body, trailers: trailers)
                }
            }
        }
    }

    private static func write(
        _ response: HTTPResponse,
        request: HTTPRequestHead,
        to transport: any HTTP1Transport,
        limits: HTTPServerLimits,
        prepared: Bool = false
    ) async throws {
        #if !hasFeature(Embedded)
        guard response.bodyStream == nil, response.connectionUpgrade == nil else {
            throw Failure.unsupportedResponse
        }
        #endif
        guard prepared || response.trailers?.isEmpty != false else { throw Failure.unsupportedResponse }
        let body = response.body ?? HTTPBody()
        let maximumChunkBytes = min(16 * 1024, limits.maximumResponseChunkBytes)
        var encoder = try HTTP1ResponseEncoder(maximumHeadBytes: limits.maximumHeaderBytes, maximumChunkBytes: maximumChunkBytes)
        let length = prepared ? HTTP1ResponseEncoder.bodyLength(for: response, method: request.method) : .known(body.count)
        let head = try encoder.encodeHead(
            version: request.version, requestMethod: request.method, status: response.status,
            headers: response.headers, bodyLength: length, closeConnection: true
        )
        guard !Task.isCancelled else { throw Failure.cancelled }
        let trailers = response.trailers ?? .init()
        if body.count <= maximumChunkBytes {
            var bytes = head.bytes
            if head.framing != .suppressed { bytes.append(contentsOf: try encoder.encodeBody(body)) }
            bytes.append(contentsOf: try encoder.encodeEnd(trailers: trailers))
            try await transport.write(HTTPBody(storage: bytes))
            return
        }
        if !trailers.isEmpty {
            var validation = encoder
            _ = try validation.encodeEnd(trailers: trailers)
        }
        try await transport.write(HTTPBody(storage: head.bytes))
        if head.framing != .suppressed {
            let bytes = body.storage
            for start in stride(from: bytes.startIndex, to: bytes.endIndex, by: maximumChunkBytes) {
                guard !Task.isCancelled else { throw Failure.cancelled }
                let end = start + min(maximumChunkBytes, bytes.endIndex - start)
                let chunk = HTTPBody(storage: HTTPBody.Storage(bytes[start..<end]))
                try await transport.write(HTTPBody(storage: try encoder.encodeBody(chunk)))
            }
        }
        let end = try encoder.encodeEnd(trailers: trailers)
        if !end.isEmpty { try await transport.write(HTTPBody(storage: end)) }
    }
}
