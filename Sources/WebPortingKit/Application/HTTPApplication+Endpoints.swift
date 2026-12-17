import _Concurrency
extension HTTPApplication where RoutingHandler == DefaultHTTPRoutingHandler {
    /// Registers an exact endpoint. A nil method accepts any HTTP method.
    public mutating func endpoint(_ path: String, method: HTTPMethod? = nil,
                                  maximumBodySize: Int? = nil,
                                  handle: @escaping @Sendable (HTTPRequest) async throws -> HTTPResponse) {
        endpoint(path, method: method, maximumBodySize: maximumBodySize) { request -> HTTPEndpointResult in
            .response(try await handle(request))
        }
    }

    /// Registers an exact endpoint that responds with raw bytes.
    public mutating func endpoint(_ path: String, method: HTTPMethod? = nil,
                                  maximumBodySize: Int? = nil,
                                  handle: @escaping HTTPRequestHandlerBytesRouteClosure) {
        endpoint(path, method: method, maximumBodySize: maximumBodySize) { request -> HTTPResponse in
            try await handle(request).http()
        }
    }

    /// Registers an endpoint that chooses an ordinary response or a live connection.
    public mutating func endpoint(_ path: String, method: HTTPMethod? = nil,
                                  maximumBodySize: Int? = nil,
                                  handle: @escaping @Sendable (HTTPRequest) async throws -> HTTPEndpointResult) {
        handler.endpoint(path, method: method, maximumBodySize: maximumBodySize,
                         route: HTTPEndpointHandler(handle: handle))
    }

    #if !hasFeature(Embedded)
    /// Registers a live endpoint. Use method: .CONNECT for HTTP/2 extended CONNECT,
    /// or method: nil to accept both HTTP/1.1 upgrades and HTTP/2 CONNECT.
    /// Throw or use the combined endpoint overload to reject a handshake.
    public mutating func connectionEndpoint(_ path: String, method: HTTPMethod? = .GET,
                                            maximumBodySize: Int? = nil,
                                            negotiate: @escaping @Sendable (HTTPRequest) async throws -> HTTPConnectionUpgrade) {
        endpoint(path, method: method, maximumBodySize: maximumBodySize) { request -> HTTPEndpointResult in
            .connection(try await negotiate(request))
        }
    }
    #endif
}
