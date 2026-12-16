import _Concurrency

/// Backend lifecycle boundary. Implementations own listeners, connections, TLS and codecs.
/// No backend-specific value may cross this boundary or the HTTPExchange boundary.
protocol HTTPServerTransport: Sendable {
    func start(host: String, port: Int) async throws
    func stop() async
}
