#if !hasFeature(Embedded)
import Foundation

/// Adapts a single HTTP/2 stream, never the shared socket, to bounded byte I/O.
private struct HTTP2LiveTransport: NativeConnection {
    let pipe: HTTPBodyPipe
    let sendBytes: @Sendable (Data) async throws -> Void
    let resetStream: @Sendable () async -> Void

    func receive(maximumBytes: Int) async throws -> NativeReceive {
        let body = try await pipe.read(upTo: maximumBytes)
        return NativeReceive(bytes: body?.data ?? Data(), isEOF: body == nil)
    }

    func send(_ bytes: Data) async throws { try await sendBytes(bytes) }

    func close() {
        pipe.finish(CancellationError())
        Task { await resetStream() }
    }
}

extension HTTP2Connection {
    func runLiveConnection(_ upgrade: HTTPConnectionUpgrade, stream id: Int) async throws {
        guard let state = streams[id], state.head.method == .CONNECT,
              state.head.connectionProtocol == upgrade.protocolName,
              !upgrade.protocolName.isEmpty,
              upgrade.protocolName.utf8.allSatisfy(isHTTPTokenByte) else {
            throw HTTPConnectionStreamError.invalidUpgrade
        }
        var fields: HTTPHeaders = [":status": "200"]
        let forbidden: Set<String> = ["connection", "upgrade", "proxy-connection", "keep-alive",
                                      "transfer-encoding", "content-length", "trailer", "te"]
        for field in upgrade.headers {
            guard !field.name.isEmpty, field.name.utf8.allSatisfy(isHTTPTokenByte),
                  !forbidden.contains(field.name.lowercased()),
                  field.value.utf8.allSatisfy({ $0 == 9 || ($0 >= 32 && $0 != 127) }),
                  field.value.first != " ", field.value.first != "\t",
                  field.value.last != " ", field.value.last != "\t" else {
                throw HTTPConnectionStreamError.invalidUpgrade
            }
            fields.add(name: field.name.lowercased(), value: field.value)
        }
        guard limits.accepts(fields) else { throw HTTPConnectionStreamError.invalidUpgrade }
        try await writer.headers(HPACKEncoder.encode(fields), stream: id, endStream: false)
        try Task.checkCancellation()
        guard streams[id] != nil else { throw HTTP2Failure.closed }
        streams[id]?.timer?.cancel()
        streams[id]?.timer = nil
        let transport = HTTP2LiveTransport(pipe: state.pipe, sendBytes: { [weak self] bytes in
            guard let self else { throw HTTP2Failure.closed }
            try await self.sendData(bytes, stream: id)
        }, resetStream: { [weak self] in
            await self?.closeLiveStream(id)
        })
        let live = HTTPConnectionStream(connection: transport,
                                        buffered: NativeReceive(bytes: Data(), isEOF: false), limits: limits)
        await live.start()
        do {
            try await withTaskCancellationHandler {
                try Task.checkCancellation()
                try await upgrade.handle(live)
                try Task.checkCancellation()
            } onCancel: { transport.close() }
            guard streams[id] != nil else { throw HTTP2Failure.closed }
            try await writer.send(.init(type: 0, flags: 1, stream: id, payload: Data()))
            streams[id]?.task = nil
            if streams[id]?.receivedEnd == true { remove(id) }
            else { await reset(id, code: 0) }
            await live.close()
        } catch {
            await live.close()
            await closeLiveStream(id)
            throw error
        }
    }

    private func closeLiveStream(_ id: Int) async {
        guard streams[id] != nil else { return }
        await reset(id, code: 8)
    }
}
#endif
