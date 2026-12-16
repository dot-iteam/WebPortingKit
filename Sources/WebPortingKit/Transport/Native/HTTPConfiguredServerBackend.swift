#if !hasFeature(Embedded)
import Foundation

/// Owns HTTP and HTTPS as one lifecycle; failure of either listener stops both.
actor HTTPConfiguredServerBackend<Handler: HTTPRoutingHandler>: HTTPServerTransport {
    let configuration: HTTPServerConfiguration
    let app: HTTPApplication<Handler>
    let limits: HTTPServerLimits
    let now: @Sendable () -> Date
    private var work: Task<Void, any Error>?
    private var stopping = false
    private var stopWaiters: [CheckedContinuation<Void, Never>] = []
    private var http: NativeHTTPServerBackend<Handler>?
    private var https: NativeHTTPServerBackend<Handler>?

    init(configuration: HTTPServerConfiguration, app: HTTPApplication<Handler>, limits: HTTPServerLimits,
         now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
        self.configuration = configuration
        self.app = app
        self.limits = limits
    }

    var httpBoundPort: Int? { get async { await http?.boundPort } }
    var httpsBoundPort: Int? { get async { await https?.boundPort } }

    func start(host: String, port: Int) async throws {
        guard work == nil else { throw HTTPServerError.alreadyRunning }
        try configuration.validate()
        try limits.validate()
        try Task.checkCancellation()
        // Freeze sources once: readiness checks and both platform TLS backends see the same bytes.
        let identity: SecureIdentityPair?
        let validity: TLSCertificateValidity?
        if case .pair(let key, let certificate) = configuration.tlsIdentity {
            let keyBytes = try key.loadPEM()
            let certificateBytes = try certificate.loadPEM()
            identity = .pair(privateKey: .data(keyBytes), certificate: .data(certificateBytes))
            validity = try TLSCertificateValidity.load(certificateBytes)
        } else { identity = nil; validity = nil }
        let availability = HTTPSAvailability(validity: validity, now: now)
        let httpGate = HTTPTransportGate(policy: configuration.transportPolicy, publicHost: configuration.publicHost,
                                         isTLS: false, availability: availability)
        let httpsGate = HTTPTransportGate(policy: configuration.transportPolicy, publicHost: configuration.publicHost,
                                          isTLS: true, availability: availability)
        let http = configuration.httpPort.map { _ in
            NativeHTTPServerBackend(app: app, limits: limits, transportGate: httpGate)
        }
        let https = identity.map {
            NativeHTTPServerBackend(identity: .secure($0, mode: configuration.httpsMode), app: app, limits: limits,
                                    transportGate: httpsGate, readiness: { availability.setPort($0) })
        }
        self.http = http
        self.https = https
        let configuration = configuration
        let task = Task {
            try await withThrowingTaskGroup(of: Void.self) { group in
                if let http, let httpPort = configuration.httpPort {
                    group.addTask { try await http.start(host: host, port: httpPort) }
                }
                if let https {
                    group.addTask { try await https.start(host: host, port: configuration.httpsPort) }
                }
                defer { group.cancelAll() }
                _ = try await group.next()
            }
        }
        work = task
        defer {
            availability.setPort(nil)
            work = nil
            self.http = nil
            self.https = nil
            stopping = false
            let waiters = stopWaiters
            stopWaiters.removeAll()
            for waiter in waiters { waiter.resume() }
        }
        do {
            try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        } catch {
            if !stopping || !(error is CancellationError) { throw error }
        }
        try Task.checkCancellation()
    }

    func stop() async {
        guard let work else { return }
        stopping = true
        work.cancel()
        _ = await work.result
        if self.work != nil { await withCheckedContinuation { stopWaiters.append($0) } }
    }
}
#endif
