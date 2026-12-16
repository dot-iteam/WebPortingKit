#if !hasFeature(Embedded)
import Foundation

extension HTTP2Connection {
    func respond(_ response: HTTPResponse, stream id: Int) async throws {
        guard streams[id] != nil else { throw HTTP2Failure.closed }
        var bodyBudget = HTTPResponseBodyBudget(remaining: limits.totalResponseBodyByteLimit)
        if response.bodyStream == nil { try bodyBudget.consume(response.body?.count ?? 0) }
        schedule(id, seconds: limits.responseTimeoutSeconds)
        var fields: HTTPHeaders = [":status": String(response.status.code)]
        let excluded: Set<String> = ["connection", "proxy-connection", "keep-alive", "transfer-encoding", "upgrade"]
        for field in response.headers where !excluded.contains(field.name.lowercased()) {
            fields.add(name: field.name.lowercased(), value: field.value)
        }
        guard limits.accepts(fields) else { throw HTTP2Failure.protocolError }
        try await writer.headers(HPACKEncoder.encode(fields), stream: id, endStream: false)
        if let stream = response.bodyStream {
            var iterator = stream.makeAsyncIterator(maximumChunkSize: min(limits.maximumResponseChunkBytes, 16384))
            do {
                while let body = try await iterator.next() {
                    try bodyBudget.consume(body.count)
                    try await sendData(body.data, stream: id)
                }
            } catch { await stream.cancel(); throw error }
        } else if let body = response.body { try await sendData(body.data, stream: id) }
        if let trailers = response.trailers, !trailers.isEmpty {
            let validated = try HTTP2RequestFields.trailers(HTTPHeaders(trailers.map { ($0.name.lowercased(), $0.value) }))
            guard limits.accepts(validated) else { throw HTTP2Failure.protocolError }
            try await writer.headers(HPACKEncoder.encode(validated), stream: id, endStream: true)
        } else {
            try await writer.send(.init(type: 0, flags: 1, stream: id, payload: Data()))
        }
        let unread = streams[id]?.receivedEnd == false
        // Do not cancel our own task until the final frame has been sent.
        streams[id]?.task = nil
        if unread {
            await reset(id, code: 0)
        } else { remove(id) }
    }

    func sendData(_ data: Data, stream id: Int) async throws {
        var offset = 0
        while offset < data.count {
            try Task.checkCancellation()
            guard !closed, let stream = streams[id] else { throw HTTP2Failure.closed }
            let available = min(sendWindow, stream.sendWindow, 16384, data.count - offset)
            if available <= 0 {
                try await withTaskCancellationHandler {
                    try Task.checkCancellation()
                    try await withCheckedThrowingContinuation { continuation in
                        streams[id]?.windowWaiter = continuation
                    }
                } onCancel: {
                    Task { await self.reset(id, code: 8) }
                }
                continue
            }
            sendWindow -= available
            streams[id]?.sendWindow -= available
            try await writer.send(.init(type: 0, flags: 0, stream: id,
                                        payload: Data(data.dropFirst(offset).prefix(available))))
            offset += available
        }
    }
}
#endif
