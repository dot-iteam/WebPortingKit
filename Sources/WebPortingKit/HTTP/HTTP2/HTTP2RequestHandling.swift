#if !hasFeature(Embedded)
import Foundation

extension HTTP2Connection {
    func headers(_ frame: HTTP2Frame) async throws {
        guard frame.stream > 0, frame.stream & 1 == 1 else { throw HTTP2Failure.protocolError }
        var fragment = frame.payload
        if frame.type == 1 {
            guard continuationStream == nil else { throw HTTP2Failure.protocolError }
            // A fragmented header block has one fixed deadline, not a fresh timeout per fragment.
            headerTimer?.cancel()
            headerTimer = Task {
                do { try await Task.sleep(for: .seconds(limits.requestTimeoutSeconds)) } catch { return }
                terminate()
            }
            headerEndStream = frame.flags & 1 != 0
            if frame.flags & 8 != 0 {
                guard let padding = fragment.first, Int(padding) < fragment.count else { throw HTTP2Failure.protocolError }
                fragment.removeFirst()
                fragment.removeLast(Int(padding))
            }
            if frame.flags & 0x20 != 0 {
                guard fragment.count >= 5 else { throw HTTP2Failure.frameSize }
                guard HTTP2Frame.integer(fragment) & 0x7fffffff != frame.stream else { throw HTTP2Failure.protocolError }
                fragment.removeFirst(5)
            }
            headerBlock.removeAll(keepingCapacity: true)
        } else {
            guard continuationStream == frame.stream else { throw HTTP2Failure.protocolError }
        }
        guard fragment.count <= limits.maximumHeaderBytes - headerBlock.count else { throw HTTP2Failure.compression }
        headerBlock.append(fragment)
        if frame.flags & 4 == 0 { continuationStream = frame.stream; return }
        continuationStream = nil
        headerTimer?.cancel()
        headerTimer = nil
        let fields = try decoder.decode(headerBlock)
        headerBlock = Data()
        // Late header blocks still update the shared compression table.
        if peerResetStreams.contains(frame.stream) { throw HTTP2Failure.streamClosed }
        if resetStreams.contains(frame.stream) { return }
        if let stream = streams[frame.stream] {
            guard !stream.receivedEnd else { await reset(frame.stream, code: 5); return }
            guard headerEndStream else { await reset(frame.stream); return }
            do {
                let trailers = try HTTP2RequestFields.trailers(fields)
                try finishRequest(frame.stream, trailers: trailers)
            } catch { await reset(frame.stream) }
            return
        }
        guard frame.stream > lastStream else {
            if skippedStreamRanges.contains(where: { $0.contains(frame.stream) }) { throw HTTP2Failure.protocolError }
            throw HTTP2Failure.streamClosed
        }
        if frame.stream > lastStream + 2 {
            guard skippedStreamRanges.count < 256 else { throw HTTP2Failure.excessiveLoad }
            skippedStreamRanges.append((lastStream == 0 ? 1 : lastStream + 2)...(frame.stream - 2))
        }
        lastStream = frame.stream
        guard !closed, !draining, streams.count < maximumStreams, activeHandlers < maximumStreams,
              let permit = requestAdmission.acquire() else { await reset(frame.stream, code: 7); return }
        let head: HTTPRequestHead
        do { head = try HTTP2RequestFields.head(fields) }
        catch { await reset(frame.stream); return }
        let id = frame.stream
        let isConnect = head.connectionProtocol != nil
        let bodyLimit = isConnect ? Int.max : exchange.bodyLimit(for: head)
        let pipe = HTTPBodyPipe(byteLimit: limits.maximumQueuedBodyBytes, chunkLimit: limits.maximumQueuedBodyChunks,
                                totalLimit: bodyLimit, consumed: { [weak self] count in
            Task { await self?.credit(id, count: count) }
        }, demand: {})
        streams[id] = HTTP2Stream(head: head, pipe: pipe,
                                  receiveWindow: min(limits.maximumQueuedBodyBytes, 65535), sendWindow: initialSendWindow)
        idleTimer?.cancel()
        schedule(id, seconds: limits.requestTimeoutSeconds)
        if headerEndStream {
            do { try finishRequest(id) }
            catch { await reset(id); return }
        }
        activeHandlers += 1
        let task = Task {
            defer {
                activeHandlers -= 1
                withExtendedLifetime(permit) {}
            }
            do {
                let body = try HTTPBodyStream(maximumChunkSize: min(limits.maximumQueuedBodyBytes, 16384),
                                              next: { try await pipe.read(upTo: $0) },
                                              onTermination: { pipe.cancel() }, trailers: { try pipe.trailers() })
                let response: HTTPResponse?
                if let rejection = exchange.transportGate?.response(for: head) {
                    response = rejection
                } else if let length = head.headers.first(name: "content-length"), let count = Int(length), count > bodyLimit {
                    response = HTTPResponse(status: .payloadTooLarge)
                } else if head.method == .CONNECT && !isConnect { response = HTTPResponse(status: .notImplemented) }
                else if head.headers.contains(name: "expect") { response = HTTPResponse(status: .expectationFailed) }
                else { response = await exchange.respond(to: head, body: nil, trailers: nil, stream: isConnect ? nil : body) }
                if var response {
                    if Task.isCancelled {
                        await response.bodyStream?.cancel()
                        await body.cancel()
                        return
                    }
                    if let upgrade = response.connectionUpgrade {
                        try await runLiveConnection(upgrade, stream: id)
                        await body.cancel()
                        return
                    }
                    // Only the live endpoint path may establish a CONNECT tunnel.
                    if isConnect, (200...299).contains(response.status.code) {
                        await response.bodyStream?.cancel()
                        response = HTTPResponse(status: .internalServerError)
                    }
                    prepareHTTPResponse(&response, method: head.method, version: .http2)
                    do { try await respond(response, stream: id) }
                    catch {
                        // HEADERS can fail before iteration begins; the producer still owns resources.
                        await response.bodyStream?.cancel()
                        throw error
                    }
                    await response.bodyStream?.cancel()
                } else { await reset(id, code: 8) }
                await body.cancel()
            } catch { await reset(id, code: 2) }
        }
        streams[id]?.task = task
    }

    func data(_ frame: HTTP2Frame) async throws {
        guard frame.stream > 0, frame.stream <= lastStream else { throw HTTP2Failure.protocolError }
        if peerResetStreams.contains(frame.stream) { throw HTTP2Failure.streamClosed }
        guard frame.payload.count <= receiveWindow else { throw HTTP2Failure.flowControl }
        receiveWindow -= frame.payload.count
        guard let stream = streams[frame.stream], !stream.receivedEnd else {
            try await creditConnection(frame.payload.count)
            await reset(frame.stream, code: 5)
            return
        }
        guard frame.payload.count <= stream.receiveWindow else {
            // Even rejected DATA consumes connection credit; refund it before resetting just this stream.
            try await creditConnection(frame.payload.count)
            await reset(frame.stream, code: 3)
            return
        }
        streams[frame.stream]?.receiveWindow -= frame.payload.count
        streams[frame.stream]?.uncreditedBytes += frame.payload.count
        var body = frame.payload
        if frame.flags & 8 != 0 {
            guard let padding = body.first, Int(padding) < body.count else { throw HTTP2Failure.protocolError }
            body.removeFirst(); body.removeLast(Int(padding))
        }
        let overhead = frame.payload.count - body.count
        if overhead > 0 { await credit(frame.stream, count: overhead) }
        do {
            try stream.pipe.offer(HTTPBody(data: body))
            streams[frame.stream]?.receivedBytes += body.count
            if let length = stream.head.headers.first(name: "content-length"), let expected = Int(length),
               (streams[frame.stream]?.receivedBytes ?? 0) > expected { throw HTTP2Failure.protocolError }
            if frame.flags & 1 != 0 { try finishRequest(frame.stream) }
        } catch {
            await reset(frame.stream, code: error is HTTP2Failure ? 1 : 11)
        }
    }

    func finishRequest(_ id: Int, trailers: HTTPHeaders = .init()) throws {
        guard let stream = streams[id] else { throw HTTP2Failure.closed }
        if let length = stream.head.headers.first(name: "content-length"), let expected = Int(length), expected != stream.receivedBytes {
            throw HTTP2Failure.protocolError
        }
        streams[id]?.receivedEnd = true
        stream.pipe.finish(trailers: trailers)
        if stream.head.connectionProtocol == nil { schedule(id, seconds: limits.responseTimeoutSeconds) }
    }

    func schedule(_ id: Int, seconds: Int64) {
        streams[id]?.timer?.cancel()
        streams[id]?.timer = Task {
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            await reset(id, code: 8)
        }
    }

    func creditConnection(_ count: Int) async throws {
        guard count > 0, !closed else { return }
        receiveWindow += count
        try await writer.send(.init(type: 8, flags: 0, stream: 0, payload: Data(HTTP2Frame.integer(count))))
    }

    func credit(_ id: Int, count: Int) async {
        guard !closed, count > 0, let stream = streams[id], count <= stream.uncreditedBytes else { return }
        streams[id]?.uncreditedBytes -= count
        do {
            try await creditConnection(count)
            if streams[id] != nil {
                streams[id]?.receiveWindow += count
                try await writer.send(.init(type: 8, flags: 0, stream: id, payload: Data(HTTP2Frame.integer(count))))
            }
        } catch { terminate() }
    }
}
#endif
