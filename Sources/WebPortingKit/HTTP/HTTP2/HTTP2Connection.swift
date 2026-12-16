#if !hasFeature(Embedded)
import Foundation

/// One actor owns the connection and stream windows. Body queues are independently bounded.
actor HTTP2Connection<Handler: HTTPRoutingHandler> {
    let connection: any NativeConnection
    let exchange: HTTPExchange<Handler>
    let limits: HTTPServerLimits
    let reader: HTTP2FrameReader
    let writer: HTTP2FrameWriter
    var decoder: HPACKDecoder
    var streams: [Int: HTTP2Stream] = [:]
    var lastStream = 0
    // Distinguish identifiers skipped by the peer from previously opened streams.
    // Bound history so deliberately sparse identifiers cannot grow memory indefinitely.
    var skippedStreamRanges: [ClosedRange<Int>] = []
    var resetStreams: Set<Int> = []
    var peerResetStreams: Set<Int> = []
    var receiveWindow = 65535
    var sendWindow = 65535
    var initialSendWindow = 65535
    var closed = false
    var settingsReceived = false
    var continuationStream: Int?
    var headerBlock = Data()
    var headerEndStream = false
    var idleTimer: Task<Void, Never>?
    var headerTimer: Task<Void, Never>?
    let maximumStreams = 16
    // RST_STREAM cancels work but cannot force an application handler to return.
    // Keep admission charged until the task actually finishes, including across connections.
    var activeHandlers = 0
    let requestAdmission: NativeAdmission
    let control: NativeConnectionControl
    var draining = false

    init(connection: any NativeConnection, exchange: HTTPExchange<Handler>, limits: HTTPServerLimits, control: NativeConnectionControl = .init(), requestAdmission: NativeAdmission = .init(limit: 4096)) {
        self.requestAdmission = requestAdmission
        self.connection = connection
        self.control = control
        self.exchange = exchange
        self.limits = limits
        reader = HTTP2FrameReader(connection: connection)
        writer = HTTP2FrameWriter(connection: connection)
        decoder = HPACKDecoder(maximumHeaderBytes: limits.maximumHeaderBytes, maximumHeaderCount: limits.maximumHeaderCount)
    }

    func run() async {
        guard control.beginRequest() else { return }
        control.setShutdownHandler { [weak self] in Task { await self?.drain() } }
        defer { terminate(); control.setShutdownHandler(nil) }
        do {
            armIdleTimer()
            try await reader.preface()
            var settings = Data([0, 3])
            settings.append(contentsOf: HTTP2Frame.integer(maximumStreams))
            settings.append(contentsOf: [0, 4])
            settings.append(contentsOf: HTTP2Frame.integer(min(limits.maximumQueuedBodyBytes, 65535)))
            settings.append(contentsOf: [0, 6])
            settings.append(contentsOf: HTTP2Frame.integer(min(limits.maximumHeaderBytes, Int(UInt32.max))))
            settings.append(contentsOf: [0, 8, 0, 0, 0, 1]) // SETTINGS_ENABLE_CONNECT_PROTOCOL
            try await writer.send(.init(type: 4, flags: 0, stream: 0, payload: settings))
            while !closed, let frame = try await reader.next() {
                try Task.checkCancellation()
                if !settingsReceived {
                    guard frame.type == 4, frame.flags & 1 == 0 else { throw HTTP2Failure.protocolError }
                    settingsReceived = true
                }
                if let continuationStream {
                    guard frame.type == 9, frame.stream == continuationStream else { throw HTTP2Failure.protocolError }
                }
                try await process(frame)
                if streams.isEmpty { armIdleTimer() }
            }
        } catch {
            let code = (error as? HTTP2Failure)?.code ?? (error is HPACKError ? 9 : 2)
            try? await writer.send(.init(type: 7, flags: 0, stream: 0,
                                        payload: Data(HTTP2Frame.integer(lastStream) + HTTP2Frame.integer(code))))
            await connection.finish()
        }
    }

    func drain() async {
        guard !draining, !closed else { return }
        draining = true
        try? await writer.send(.init(type: 7, flags: 0, stream: 0,
                                    payload: Data(HTTP2Frame.integer(lastStream) + HTTP2Frame.integer(0))))
        for id in Array(streams.keys) where streams[id]?.head.connectionProtocol != nil {
            await reset(id, code: 8)
        }
        if streams.isEmpty { terminate() }
    }

    func terminate() {
        guard !closed else { return }
        closed = true
        idleTimer?.cancel()
        headerTimer?.cancel()
        for stream in streams.values {
            stream.pipe.finish(CancellationError())
            stream.task?.cancel()
            stream.timer?.cancel()
            stream.windowWaiter?.resume(throwing: HTTP2Failure.closed)
        }
        streams.removeAll()
        connection.close()
    }

    func armIdleTimer() {
        idleTimer?.cancel()
        idleTimer = Task {
            do { try await Task.sleep(for: .seconds(limits.idleTimeoutSeconds)) } catch { return }
            if streams.isEmpty { terminate() }
        }
    }

    func process(_ frame: HTTP2Frame) async throws {
        switch frame.type {
        case 0: try await data(frame)
        case 1, 9: try await headers(frame)
        case 2:
            guard frame.stream != 0 else { throw HTTP2Failure.protocolError }
            guard frame.payload.count == 5 else { await reset(frame.stream, code: 6); return }
            guard HTTP2Frame.integer(frame.payload) & 0x7fffffff != frame.stream else {
                await reset(frame.stream, code: 1)
                return
            }
        case 3:
            guard frame.stream > 0, frame.stream <= lastStream else { throw HTTP2Failure.protocolError }
            guard frame.payload.count == 4 else { throw HTTP2Failure.frameSize }
            try rememberReset(frame.stream)
            peerResetStreams.insert(frame.stream)
            remove(frame.stream)
        case 4: try await settings(frame)
        case 5: throw HTTP2Failure.protocolError
        case 6:
            guard frame.stream == 0 else { throw HTTP2Failure.protocolError }
            guard frame.payload.count == 8 else { throw HTTP2Failure.frameSize }
            if frame.flags & 1 == 0 { try await writer.send(.init(type: 6, flags: 1, stream: 0, payload: frame.payload)) }
        case 7:
            guard frame.stream == 0 else { throw HTTP2Failure.protocolError }
            guard frame.payload.count >= 8 else { throw HTTP2Failure.frameSize }
            if HTTP2Frame.integer(Data(frame.payload.dropFirst(4))) == 0 {
                await drain()
            } else { terminate() }
        case 8: try await windowUpdate(frame)
        default: break // Extension frame types are ignored as required by RFC 9113.
        }
    }

    func remove(_ id: Int, finishDraining: Bool = true) {
        guard let stream = streams.removeValue(forKey: id) else { return }
        if stream.uncreditedBytes > 0 {
            receiveWindow += stream.uncreditedBytes
            let count = stream.uncreditedBytes
            Task {
                try? await writer.send(.init(type: 8, flags: 0, stream: 0, payload: Data(HTTP2Frame.integer(count))))
            }
        }
        stream.pipe.finish(CancellationError())
        stream.task?.cancel()
        stream.timer?.cancel()
        stream.windowWaiter?.resume(throwing: HTTP2Failure.closed)
        if streams.isEmpty {
            if draining {
                if finishDraining { terminate() }
            } else { armIdleTimer() }
        }
    }

    func reset(_ id: Int, code: Int = 1) async {
        guard !closed, !resetStreams.contains(id) else { return }
        do { try rememberReset(id) }
        catch {
            try? await writer.send(.init(type: 7, flags: 0, stream: 0,
                                        payload: Data(HTTP2Frame.integer(lastStream) + HTTP2Frame.integer(11))))
            terminate()
            return
        }
        remove(id, finishDraining: false)
        // remove cancels the handler, which may be the task requesting this reset.
        // Send the control frame from an uncancelled task, before closing a drained socket.
        let writer = writer
        await Task {
            try? await writer.send(.init(type: 3, flags: 0, stream: id, payload: Data(HTTP2Frame.integer(code))))
        }.value
        if draining, streams.isEmpty { terminate() }
    }

    func rememberReset(_ id: Int) throws {
        guard !resetStreams.contains(id) else { return }
        // Retain cancellation ownership before cancelling work that can reenter reset().
        // End the connection rather than forget old resets or retain unbounded history.
        guard resetStreams.count < 256 else { throw HTTP2Failure.excessiveLoad }
        resetStreams.insert(id)
    }

    func settings(_ frame: HTTP2Frame) async throws {
        guard frame.stream == 0 else { throw HTTP2Failure.protocolError }
        if frame.flags & 1 != 0 {
            guard frame.payload.isEmpty else { throw HTTP2Failure.frameSize }
            return
        }
        guard frame.payload.count % 6 == 0 else { throw HTTP2Failure.frameSize }
        let bytes = Array(frame.payload)
        for offset in stride(from: 0, to: bytes.count, by: 6) {
            let key = Int(bytes[offset]) << 8 | Int(bytes[offset + 1])
            let value = HTTP2Frame.integer(Data(bytes[(offset + 2)..<(offset + 6)]))
            switch key {
            case 2, 8: guard value <= 1 else { throw HTTP2Failure.protocolError }
            case 4:
                guard value <= 0x7fffffff else { throw HTTP2Failure.flowControl }
                let change = value - initialSendWindow
                for id in streams.keys {
                    guard let window = streams[id]?.sendWindow, window + change <= 0x7fffffff else { throw HTTP2Failure.flowControl }
                    streams[id]?.sendWindow += change
                }
                initialSendWindow = value
                resumeWriters()
            case 5: guard (16384...16777215).contains(value) else { throw HTTP2Failure.protocolError }
            default: break
            }
        }
        try await writer.send(.init(type: 4, flags: 1, stream: 0, payload: Data()))
    }

    func windowUpdate(_ frame: HTTP2Frame) async throws {
        guard frame.payload.count == 4 else { throw HTTP2Failure.frameSize }
        let increment = HTTP2Frame.integer(frame.payload) & 0x7fffffff
        if frame.stream == 0 {
            guard increment > 0 else { throw HTTP2Failure.protocolError }
            guard sendWindow <= 0x7fffffff - increment else { throw HTTP2Failure.flowControl }
            sendWindow += increment
        } else if let stream = streams[frame.stream] {
            guard increment > 0 else { await reset(frame.stream, code: 1); return }
            guard stream.sendWindow <= 0x7fffffff - increment else { await reset(frame.stream, code: 3); return }
            streams[frame.stream]?.sendWindow += increment
        } else if frame.stream > lastStream { throw HTTP2Failure.protocolError }
        resumeWriters()
    }

    func resumeWriters() {
        guard sendWindow > 0 else { return }
        for id in streams.keys where (streams[id]?.sendWindow ?? 0) > 0 {
            let waiter = streams[id]?.windowWaiter
            streams[id]?.windowWaiter = nil
            waiter?.resume()
        }
    }
}
#endif
