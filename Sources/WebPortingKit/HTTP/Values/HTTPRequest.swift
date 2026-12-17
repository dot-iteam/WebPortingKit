#if !hasFeature(Embedded)
import Foundation

/// A normalized HTTP request passed to middleware and route handlers.
public struct HTTPRequest: Sendable {
    /// Per-request async context storage.
    public let context: RequestContext = RequestContext()

    /// The request URL parsed from the request target.
    public let url: URL

    /// The original percent-encoded query, excluding the question mark.
    public let query: String?

    /// The protocol requested by HTTP/2 extended CONNECT, otherwise nil.
    public let connectionProtocol: String?

    /// The HTTP method.
    public let method: HTTPMethod

    /// URL components for ``url``.
    public var urlComponents: URLComponents {
        .init(url: url, resolvingAgainstBaseURL: false) ?? URLComponents()
    }

    /// Request headers.
    public let headers: HTTPHeaders

    /// Request body bytes, if any.
    public let body: HTTPBody?

    /// Single-use network body. Read through collectBody(upTo:) or iterate this stream.
    public let bodyStream: HTTPBodyStream?

    /// Request trailers, if any.
    public let trailers: HTTPHeaders?

    /// Parsed request cookies.
    public let cookies: [String: String]

    public init(url: URL, method: HTTPMethod, headers: HTTPHeaders = .init(),
                body: HTTPBody? = nil, trailers: HTTPHeaders? = nil, cookies: [String: String]? = nil,
                bodyStream: HTTPBodyStream? = nil, connectionProtocol: String? = nil) {
        self.connectionProtocol = connectionProtocol
        self.url = url
        self.query = url.query(percentEncoded: true)
        self.path = requestPath(url.path(percentEncoded: true)) ?? []
        self.method = method
        self.headers = headers
        self.body = bodyStream == nil ? body : nil
        self.bodyStream = bodyStream
        self.trailers = trailers
        self.cookies = cookies ?? getRequestCookies(headers: headers)
    }

    /// Case-preserving components, decoded once after splitting on literal slashes.
    public let path: [String]

    /// Lowercased path components for case-insensitive route matching.
    public var normalizedPath: [String] { path.normalizedPath }
}

#endif

extension Array<String> {
    /// Lowercased path components for route matching.
    public var normalizedPath: [String] {
        self.map { $0.lowercased() }
    }
}
