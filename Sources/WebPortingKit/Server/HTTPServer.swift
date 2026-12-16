/// An HTTP server whose transport implementation is private to WebPortingKit.
public final class HTTPServer<RoutingHandler: HTTPRoutingHandler>: Sendable {
    public static var defaultMaximumBodySize: Int { HTTPServerLimits().totalRequestBodyByteLimit }
    private let transport: any HTTPServerTransport
    #if !hasFeature(Embedded)
    private let usesConfiguredPorts: Bool
    #endif

    public init(
        identity: HTTPServerIdentity = .http,
        app: HTTPApplication<RoutingHandler>,
        limits: HTTPServerLimits = .init()
    ) {
        #if hasFeature(Embedded)
        transport = EmbeddedServerBackend(app: app, limits: limits)
        #else
        usesConfiguredPorts = false
        transport = NativeHTTPServerBackend(identity: identity, app: app, limits: limits)
        #endif
    }

    #if !hasFeature(Embedded)
    /// Serves one application through centrally configured HTTP and HTTPS listeners.
    /// Start this server with start(host:); listener ports come from configuration.
    public init(configuration: HTTPServerConfiguration, app: HTTPApplication<RoutingHandler>,
                limits: HTTPServerLimits = .init()) {
        usesConfiguredPorts = true
        transport = HTTPConfiguredServerBackend(configuration: configuration, app: app, limits: limits)
    }

    public func start(host: String) async throws {
        guard usesConfiguredPorts else { throw HTTPServerError.invalidConfiguration }
        try await transport.start(host: host, port: 0)
    }

    // Dependency injection for backend contract tests; no transport types enter public API.
    init(transport: any HTTPServerTransport) { self.transport = transport; usesConfiguredPorts = false }

    #endif

    /// Binds and serves until stopped. Repeated starts while running throw HTTPServerError.alreadyRunning.
    public func start(host: String, port: Int) async throws {
        #if !hasFeature(Embedded)
        guard !usesConfiguredPorts else { throw HTTPServerError.invalidConfiguration }
        #endif
        try await transport.start(host: host, port: port)
    }

    /// Stops the server. Calling this before start is a no-op.
    public func stop() async { await transport.stop() }
}
