#if !hasFeature(Embedded)
/// A requested HTTP/1.1 protocol switch or HTTP/2 extended CONNECT session.
/// WPK validates and sends the appropriate 101 or 200 handshake
/// before invoking the handler. The protocol implementation supplies its own
/// additional handshake checks and fields (for example WebSocket authentication).
public struct HTTPConnectionUpgrade: Sendable {
    public let protocolName: String
    public let headers: HTTPHeaders
    public let handle: @Sendable (HTTPConnectionStream) async throws -> Void

    public init(protocolName: String, headers: HTTPHeaders = .init(),
                handle: @escaping @Sendable (HTTPConnectionStream) async throws -> Void) {
        self.protocolName = protocolName
        self.headers = headers
        self.handle = handle
    }
}
#endif
