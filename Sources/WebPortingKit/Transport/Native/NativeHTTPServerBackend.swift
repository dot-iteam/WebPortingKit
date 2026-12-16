#if !hasFeature(Embedded)
import Foundation

/// OS-backed HTTP/1 and HTTP/2 server with bounded admission and graceful shutdown.
actor NativeHTTPServerBackend<RoutingHandler: HTTPRoutingHandler>: HTTPServerTransport {
    private let identity: HTTPServerIdentity
    #if os(Linux)
    private var tlsContext: OpenSSLContext?
    #endif
    private let limits: HTTPServerLimits
    private let listenerFactory: @Sendable () throws -> any NativeListener
    private let exchange: HTTPExchange<RoutingHandler>
    private let readiness: @Sendable (Int?) -> Void
    private let admission: NativeAdmission
    private let requestAdmission = NativeAdmission(limit: 4096)
    private var runID: UUID?
    private var stopping = false
    var isStopping: Bool { stopping }
    private var listenerFailure: (any Error)?
    private var listener: (any NativeListener)?
    private var completion: CheckedContinuation<Void, Never>?
    private var stopWaiters: [CheckedContinuation<Void, Never>] = []
    private var drain: CheckedContinuation<Void, Never>?
    private struct Connection {
        let bytes: any NativeConnection
        let control: NativeConnectionControl
        let work: Task<Void, Never>
    }
    private var connections: [UUID: Connection] = [:]
    private(set) var boundPort: Int?

    init(identity: HTTPServerIdentity = .http, app: HTTPApplication<RoutingHandler>, limits: HTTPServerLimits = .init(),
         listenerFactory: (@Sendable () throws -> any NativeListener)? = nil,
         transportGate: HTTPTransportGate? = nil, readiness: @escaping @Sendable (Int?) -> Void = { _ in }) {
        self.readiness = readiness
        self.listenerFactory = listenerFactory ?? { try makeNativeListener(identity: identity) }
        self.identity = identity
        self.limits = limits
        admission = NativeAdmission(limit: limits.maximumConnections)
        exchange = HTTPExchange(app: app, maximumBodySize: limits.maximumRequestBodyBytes, transportGate: transportGate)
    }

    func start(host: String, port: Int) async throws {
        guard runID == nil else { throw HTTPServerError.alreadyRunning }
        try limits.validate()
        #if os(Linux)
        if case .secure(let pair, let mode) = identity {
            tlsContext = try OpenSSLContext(identity: pair, mode: mode)
        }
        #endif
        guard !host.isEmpty, (0...65535).contains(port) else { throw HTTPServerError.invalidConfiguration }
        try Task.checkCancellation()
        let id = UUID()
        let listener = try listenerFactory()
        let admission = self.admission
        runID = id
        self.listener = listener
        defer {
            listener.close()
            for connection in connections.values { connection.bytes.close(); connection.work.cancel() }
            connections.removeAll()
            self.listener = nil
            let drainWaiter = drain
            drain = nil
            drainWaiter?.resume()
            readiness(nil)
            boundPort = nil
            runID = nil
            stopping = false
            listenerFailure = nil
            let waiters = stopWaiters
            stopWaiters.removeAll()
            for waiter in waiters { waiter.resume() }
        }
        do {
            try await withTaskCancellationHandler {
                do {
                    let port = try await listener.start(host: host == "localhost" ? "127.0.0.1" : host, port: port, accept: { [weak self] connection in
                        guard let self else { connection.close(); return }
                        guard let permit = admission.acquire() else { connection.close(); return }
                        Task { await self.accept(connection, permit: permit, run: id) }
                    }, failed: { [weak self] error in
                        guard let self else { return }
                        Task { await self.listenerFailed(error, run: id) }
                    })
                    if !stopping {
                        boundPort = port
                        readiness(port)
                        await withCheckedContinuation { completion = $0 }
                    } else if !connections.isEmpty {
                        await withCheckedContinuation { completion = $0 }
                    }
                } catch {
                    if !stopping { throw error }
                    if !connections.isEmpty { await withCheckedContinuation { completion = $0 } }
                }
            } onCancel: { Task { await self.stop(run: id) } }
        } catch {
            listener.close()
            await listener.waitUntilClosed()
            throw error
        }
        listener.close()
        await listener.waitUntilClosed()
        try Task.checkCancellation()
        if let listenerFailure { throw listenerFailure }
    }

    private func listenerFailed(_ error: any Error, run: UUID) async {
        guard runID == run, !stopping else { return }
        listenerFailure = error
        await stop(run: run)
    }

    func stop() async { if let id = runID { await stop(run: id) } }

    private func stop(run id: UUID) async {
        guard runID == id else { return }
        if stopping {
            await withCheckedContinuation { stopWaiters.append($0) }
            return
        }
        stopping = true
        listener?.close()
        for connection in connections.values where connection.control.drain() { connection.bytes.close() }
        if !connections.isEmpty {
            let timer = Task {
                try? await Task.sleep(for: .seconds(limits.shutdownGracePeriodSeconds))
                if !Task.isCancelled { self.forceClose(run: id) }
            }
            await withCheckedContinuation { drain = $0 }
            timer.cancel()
        }
        guard runID == id else { return }
        let waiting = completion
        completion = nil
        waiting?.resume()
        await withCheckedContinuation { stopWaiters.append($0) }
    }

    private func forceClose(run id: UUID) {
        guard runID == id else { return }
        for connection in connections.values { connection.bytes.close(); connection.work.cancel() }
        connections.removeAll()
        let waiting = drain
        drain = nil
        waiting?.resume()
    }

    private func accept(_ connection: any NativeConnection, permit: NativeConnectionPermit, run id: UUID) {
        // Admission bounds the number of concurrent connection tasks.
        guard runID == id, !stopping else { connection.close(); return }
        var connection = connection
        #if os(Linux)
        if let tlsContext {
            do { connection = try OpenSSLConnection(connection: connection, context: tlsContext) }
            catch { connection.close(); return }
        }
        #endif
        let connectionID = UUID()
        let exchange = self.exchange
        let limits = self.limits
        let control = NativeConnectionControl()
        let protocolMode: HTTPSProtocolMode
        switch identity {
        case .http: protocolMode = .http1
        case .secure(_, let mode): protocolMode = mode
        }
        let task = Task {
            // Even forced shutdown cannot stop noncooperative code. Keep charging
            // its permit across restarts until the task actually returns.
            defer { withExtendedLifetime(permit) {} }
            // Expiration also ends active TLS responses and upgraded sessions. No plaintext downgrade.
            let expiration: Task<Void, Never>?
            if let gate = exchange.transportGate, gate.isTLS {
                guard gate.availability.availablePort != nil else {
                    connection.close()
                    self.finished(connectionID, run: id)
                    return
                }
                let bytes = connection
                expiration = Task {
                    while !Task.isCancelled {
                        guard let validity = gate.availability.validity else { bytes.close(); return }
                        let remaining = validity.notAfter.timeIntervalSince(gate.availability.now())
                        if remaining <= 0 || !validity.contains(gate.availability.now()) {
                            bytes.close()
                            self.expire(connectionID, run: id)
                            return
                        }
                        do { try await Task.sleep(for: .seconds(min(remaining, 1))) } catch { return }
                    }
                }
            } else { expiration = nil }
            defer { expiration?.cancel() }
            await NativeHTTPConnection.serve(connection, exchange: exchange, limits: limits, control: control, protocolMode: protocolMode, requestAdmission: requestAdmission)
            self.finished(connectionID, run: id)
        }
        connections[connectionID] = Connection(bytes: connection, control: control, work: task)
    }

    private func expire(_ id: UUID, run: UUID) {
        guard runID == run, let connection = connections[id] else { return }
        connection.bytes.close()
        connection.work.cancel()
    }

    private func finished(_ id: UUID, run: UUID) {
        guard runID == run else { return }
        connections.removeValue(forKey: id)
        if stopping, connections.isEmpty {
            let waiting = drain
            drain = nil
            waiting?.resume()
        }
    }
}
#endif
