#if hasFeature(Embedded)
import _Concurrency

/// One actor owns admission, deadlines and shutdown for a buffered HTTP/1 listener.
actor EmbeddedServerBackend<Router: HTTPRoutingHandler>: HTTPServerTransport {
    private struct Client {
        let socket: TCPConnection
        let work: Task<Void, Never>
        var deadline: UInt64
        var responding = false
        var expired = false

        func cancel() {
            socket.shutdown()
            work.cancel()
        }
    }

    private let app: HTTPApplication<Router>
    private let limits: HTTPServerLimits
    private var listener: TCPListener?
    private var nextID: UInt64 = 0
    private var clients: [UInt64: Client] = [:]
    private var monitoring = false
    private var stopping = false
    private var drain: UnsafeContinuation<Void, Never>?
    private var waiters: [UnsafeContinuation<Void, Never>] = []

    init(app: HTTPApplication<Router>, limits: HTTPServerLimits) {
        self.app = app
        self.limits = limits
    }

    func start(host: String, port: Int) async throws {
        guard listener == nil else { throw HTTPServerError.alreadyRunning }
        guard let port = UInt16(exactly: port), !host.isEmpty, !host.utf8.contains(0) else {
            throw HTTPServerError.invalidConfiguration
        }
        try limits.validate()
        let listener = try TCPListener(host: host == "localhost" ? "127.0.0.1" : host, port: port)
        self.listener = listener
        var failure: TCPError?
        while !stopping && !Task.isCancelled {
            let socket: TCPConnection
            do throws(TCPError) { socket = try await listener.accept() }
            catch {
                if !stopping { failure = error }
                break
            }
            guard !stopping, !Task.isCancelled, clients.count < limits.maximumConnections else {
                socket.shutdown()
                await Task.yield()
                continue
            }
            admit(socket)
        }
        listener.close()
        stopping = true
        await drainClients()
        self.listener = nil
        stopping = false
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
        if Task.isCancelled { throw HTTP1Connection.Failure.cancelled }
        if let failure { throw failure }
    }

    func stop() async {
        guard let listener else { return }
        stopping = true
        listener.close()
        await withUnsafeContinuation { waiters.append($0) }
    }

    private func admit(_ socket: TCPConnection) {
        nextID &+= 1
        let id = nextID
        let work = Task {
            await self.serve(socket, id: id)
            self.clients.removeValue(forKey: id)
            self.resumeDrainIfReady()
        }
        clients[id] = Client(socket: socket, work: work, deadline: deadline(after: limits.idleTimeoutSeconds))
        if !monitoring {
            monitoring = true
            Task { await self.monitor() }
        }
    }

    private func deadline(after seconds: Int64) -> UInt64 {
        EmbeddedClock.milliseconds + UInt64(seconds) * 1000
    }

    /// Switching phases is the only way to extend a deadline. Trickle traffic
    /// cannot keep a request alive. Timer failure closes outstanding clients.
    private func advance(_ id: UInt64, responding: Bool) -> Bool {
        guard let client = clients[id], !client.expired, !stopping,
              client.deadline > EmbeddedClock.milliseconds else { return false }
        clients[id]?.responding = responding
        clients[id]?.deadline = deadline(after: responding ? limits.responseTimeoutSeconds : limits.requestTimeoutSeconds)
        return true
    }

    private func monitor() async {
        defer { monitoring = false }
        while clients.values.contains(where: { !$0.expired }) {
            let scheduled = await EmbeddedClock.tick()
            let now = EmbeddedClock.milliseconds
            for (id, client) in clients where !client.expired && (!scheduled || client.deadline <= now) {
                expire(id)
            }
            resumeDrainIfReady()
        }
    }

    private func expire(_ id: UInt64) {
        // Retain the slot across restarts until a cancelled handler actually exits.
        clients[id]?.expired = true
        clients[id]?.cancel()
    }

    private func drainClients() async {
        let cutoff = deadline(after: limits.shutdownGracePeriodSeconds)
        for (id, client) in clients where !client.expired {
            if !client.responding || limits.shutdownGracePeriodSeconds == 0 {
                expire(id)
            } else {
                clients[id]?.deadline = min(cutoff, client.deadline)
            }
        }
        if clients.values.contains(where: { !$0.expired }) {
            await withUnsafeContinuation { drain = $0 }
        }
    }

    private func resumeDrainIfReady() {
        guard let drain, !clients.values.contains(where: { !$0.expired }) else { return }
        self.drain = nil
        drain.resume()
    }

    private func serve(_ socket: TCPConnection, id: UInt64) async {
        let policy = HTTP1Connection.ApplicationPolicy(
            limits: limits,
            routeLimit: { [app] in app.handler.maximumBodySize(for: $0) },
            beginBody: { await self.advance(id, responding: false) },
            finishRejection: { socket.finishRejection() }
        )
        do {
            try await HTTP1Connection.serveBuffered(socket, policy: policy) { [app] input in
                guard await self.advance(id, responding: true) else { return nil }
                guard let path = requestPath(input.head.uri) else { return HTTPResponse(status: .badRequest) }
                return await app.dispatch(HTTPRequest(input, path: path))
            }
        } catch {
            // A failed connection is isolated from the listener.
            socket.shutdown()
        }
    }
}
#endif
