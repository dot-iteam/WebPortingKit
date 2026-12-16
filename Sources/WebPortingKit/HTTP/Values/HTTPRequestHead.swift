/// Metadata available before the body arrives, used for per-route limits.
public struct HTTPRequestHead: Sendable {
    public var version: HTTPVersion
    public var method: HTTPMethod
    public var uri: String
    /// The protocol requested by HTTP/2 extended CONNECT, otherwise nil.
    public var connectionProtocol: String? = nil
    public var headers: HTTPHeaders
    public init(version: HTTPVersion = .http1_1, method: HTTPMethod, uri: String, headers: HTTPHeaders = .init(), connectionProtocol: String? = nil) {
        self.connectionProtocol = connectionProtocol
        self.version = version
        self.method = method
        self.uri = uri
        self.headers = headers
    }
}
