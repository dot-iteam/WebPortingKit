#if !hasFeature(Embedded)
import Foundation

enum NativeHTTPConnection {
    static func serve<Handler: HTTPRoutingHandler>(_ connection: any NativeConnection,
                                                    exchange: HTTPExchange<Handler>, limits: HTTPServerLimits,
                                                    control: NativeConnectionControl = .init(), protocolMode: HTTPSProtocolMode = .negotiated1to2,
                                                    requestAdmission: NativeAdmission = .init(limit: 4096)) async {
        let deadline = NativeDeadline(connection)
        let work = Task {
            await deadline.schedule(seconds: limits.idleTimeoutSeconds)
            await run(connection, exchange: exchange, limits: limits, deadline: deadline, control: control, protocolMode: protocolMode, requestAdmission: requestAdmission)
        }
        await deadline.install(work: work)
        await withTaskCancellationHandler {
            await work.value
        } onCancel: { connection.close(); work.cancel() }
        await deadline.finish()
        await connection.finish()
    }

    private static func run<Handler: HTTPRoutingHandler>(_ connection: any NativeConnection,
                                                         exchange: HTTPExchange<Handler>, limits: HTTPServerLimits,
                                                         deadline: NativeDeadline, control: NativeConnectionControl, protocolMode: HTTPSProtocolMode,
                                                         requestAdmission: NativeAdmission) async {
        var responseStarted = false
        var requestStream: HTTPBodyStream?
        var responseStream: HTTPBodyStream?
        do {
            let negotiated = try await connection.handshake()
            guard protocolMode != .http2 || negotiated == .http2,
                  protocolMode != .http1 || negotiated != .http2 else { return }
            if negotiated == .http2 {
                await deadline.finish()
                await HTTP2Connection(connection: connection, exchange: exchange, limits: limits, control: control, requestAdmission: requestAdmission).run()
                return
            }
            let reader = try NativeRequestReader(connection: connection, limits: limits)
            while let (nextHead, framing) = try await reader.readHead() {
                guard control.beginRequest() else { return }
                var head = nextHead
                responseStarted = false
                await deadline.schedule(seconds: limits.requestTimeoutSeconds)
                try head.normalizeRequestTarget()
                if let response = exchange.transportGate?.response(for: head) {
                    var encoder = try HTTP1ResponseEncoder(maximumHeadBytes: limits.maximumHeaderBytes)
                    let output = try encoder.encodeHead(version: head.version, requestMethod: head.method,
                        status: response.status, headers: response.headers, bodyLength: .known(0), closeConnection: true)
                    responseStarted = true
                    try await connection.send(output.bytes)
                    return
                }
                // Unsupported protocol transitions are rejected before routing or waiting for a body.
                if head.headers.contains(name: "expect") {
                    try await reject(.expectationFailed, on: connection)
                    return
                }
                if head.method == .CONNECT {
                    try await reject(.notImplemented, on: connection)
                    return
                }
                let noRequestBody = framing == .none || framing == .contentLength(0)
                if noRequestBody { await deadline.beginResponse(seconds: limits.responseTimeoutSeconds) }
                let requestedClose = head.headers["connection"].contains { field in
                    field.split(separator: ",").contains { http1ConnectionOption($0) == "close" }
                }
                try await reader.setBodyLimit(exchange.bodyLimit(for: head))
                let stream = try HTTPBodyStream(maximumChunkSize: min(limits.maximumQueuedBodyBytes, 64 * 1024), next: { size in
                    let body = try await reader.readBody(upTo: size)
                    if body == nil { await deadline.beginResponse(seconds: limits.responseTimeoutSeconds) }
                    return body
                }, trailers: { try await reader.receivedTrailers() })
                requestStream = stream
                if noRequestBody { _ = try await reader.readBody(upTo: 1) }
                guard let response = await exchange.respond(to: head, body: nil, trailers: nil, stream: stream) else {
                    await stream.cancel()
                    return
                }
                if let upgrade = response.connectionUpgrade {
                    let handshake = try HTTP1UpgradeHandshake.encode(upgrade, request: head, limits: limits)
                    let buffered = try await reader.detachForUpgrade()
                    await stream.cancel()
                    requestStream = nil
                    try Task.checkCancellation()
                    responseStarted = true
                    try await connection.send(handshake)
                    await deadline.finish()
                    try await NativeConnectionUpgrade.run(upgrade, connection: connection, buffered: buffered,
                                                          limits: limits, control: control)
                    return
                }
                responseStream = response.bodyStream
                var bodyBudget = HTTPResponseBodyBudget(remaining: limits.totalResponseBodyByteLimit)
                if response.bodyStream == nil { try bodyBudget.consume(response.body?.count ?? 0) }
                try await reader.checkFailure()
                try Task.checkCancellation()
                await deadline.beginResponse(seconds: limits.responseTimeoutSeconds)
                var encoder = try HTTP1ResponseEncoder(maximumHeadBytes: limits.maximumHeaderBytes,
                                                       maximumChunkBytes: limits.maximumResponseChunkBytes)
                let length = HTTP1ResponseEncoder.bodyLength(for: response, method: head.method)
                let encoded = try encoder.encodeHead(version: head.version, requestMethod: head.method,
                                                     status: response.status, headers: response.headers,
                                                     bodyLength: length, closeConnection: requestedClose)
                if encoded.framing == .chunked {
                    var validation = encoder
                    _ = try validation.encodeEnd(trailers: response.trailers ?? .init())
                }
                // A small buffered response needs one transport write, not separate header,
                // body and terminator writes. Keep the extra allocation bounded to one chunk.
                let coalesce = response.bodyStream == nil &&
                    (response.body?.count ?? 0) <= min(limits.maximumResponseChunkBytes, 16 * 1024)
                responseStarted = true
                if coalesce {
                    var output = encoded.bytes
                    if encoded.framing != .suppressed, let body = response.body {
                        output.append(try encoder.encodeBody(body))
                    }
                    output.append(try encoder.encodeEnd(trailers: encoded.framing == .suppressed ? .init() : (response.trailers ?? .init())))
                    try await connection.send(output)
                } else {
                    try await connection.send(encoded.bytes)
                    if encoded.framing != .suppressed {
                        if let bodyStream = response.bodyStream {
                            var iterator = bodyStream.makeAsyncIterator(maximumChunkSize: limits.maximumResponseChunkBytes)
                            while let body = try await iterator.next() {
                                try Task.checkCancellation()
                                try bodyBudget.consume(body.count)
                                try await connection.send(encoder.encodeBody(body))
                            }
                        } else if let body = response.body {
                            var offset = 0
                            while offset < body.count {
                                let count = min(limits.maximumResponseChunkBytes, body.count - offset)
                                let start = body.data.startIndex + offset
                                try await connection.send(encoder.encodeBody(HTTPBody(data: body.data.subdata(in: start..<(start + count)))))
                                offset += count
                            }
                        }
                    }
                    let trailers = encoded.framing == .suppressed ? HTTPHeaders() : (response.trailers ?? .init())
                    let end = try encoder.encodeEnd(trailers: trailers)
                    if !end.isEmpty { try await connection.send(end) }
                }
                await responseStream?.cancel()
                responseStream = nil
                // An early response with unread input closes the connection; never interpret a body as another request.
                let reusable = await reader.prepareNextRequest()
                await requestStream?.cancel()
                requestStream = nil
                guard control.finishRequest(), reusable, !encoded.closesConnection else { return }
                await deadline.nextRequest(seconds: limits.idleTimeoutSeconds)
            }

        } catch {
            if !responseStarted, !Task.isCancelled {
                let status: HTTPResponseStatus
                switch error {
                case HTTP1RequestDecoder.Failure.bodyTooLarge, HTTPBodyStreamError.limitExceeded: status = .payloadTooLarge
                case HTTP1RequestDecoder.Failure.headTooLarge, HTTP1RequestDecoder.Failure.tooManyHeaders: status = .requestHeaderFieldsTooLarge
                case is HTTP1ResponseEncoder.Failure, is HTTPResponseBodyLimitExceeded: status = .internalServerError
                default: status = .badRequest
                }
                try? await reject(status, on: connection)
            }
        }
        await responseStream?.cancel()
        await requestStream?.cancel()
    }

    private static func reject(_ status: HTTPResponseStatus, on connection: any NativeConnection) async throws {
        var encoder = try HTTP1ResponseEncoder()
        let head = try encoder.encodeHead(version: .http1_1, requestMethod: .GET, status: status,
                                          headers: .init(), bodyLength: .known(0), closeConnection: true)
        try await connection.send(head.bytes)
        _ = try encoder.encodeEnd()
    }
}
#endif
