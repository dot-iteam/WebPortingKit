/// HTTPS application protocol mode for secure servers.
public enum HTTPSProtocolMode: Sendable {
    /// Serve HTTP/1.1 over TLS.
    case http1

    /// Serve HTTP/2 over TLS.
    case http2

    /// Negotiate HTTP/2 or HTTP/1.1 with ALPN over TCP/TLS; excludes HTTP/3.
    case negotiated1to2
}

/// Network identity used by ``HTTPServer``.
public enum HTTPServerIdentity: Sendable {
    #if !hasFeature(Embedded)
    /// Serve HTTPS using the supplied key/certificate pair and protocol mode.
    case secure(SecureIdentityPair, mode: HTTPSProtocolMode = .http2)

    #endif
    /// Serve plain HTTP/1.1 without TLS.
    case http
}

/// Errors thrown while configuring or starting an HTTP server.
public enum HTTPServerError: Error, Sendable {
    /// The server could not create a valid listener or TLS identity.
    case invalidConfiguration

    /// This instance is already starting, serving or stopping.
    case alreadyRunning

    /// The selected transport does not support this identity or protocol.
    case unsupportedTransportConfiguration
}
