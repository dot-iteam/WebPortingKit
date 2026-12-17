#if hasFeature(Embedded)
import _Concurrency

/// Buffered request delivered by the Embedded HTTP server.
public struct HTTPRequest: Sendable {
    public let context = RequestContext()
    public let path: [String]
    /// The original percent-encoded query, excluding the question mark.
    public let query: String?
    public var normalizedPath: [String] { path.normalizedPath }
    public let method: HTTPMethod
    public let headers: HTTPHeaders
    public let body: HTTPBody?
    public let trailers: HTTPHeaders?
    public let connectionProtocol: String?
    public let cookies: [String: String]

    init(_ input: HTTP1Request, path: [String]) {
        self.init(path: path, query: requestQuery(input.head.uri), method: input.head.method,
                  headers: input.head.headers, body: input.body, trailers: input.trailers,
                  cookies: nil, connectionProtocol: input.head.connectionProtocol)
    }

    init(path: [String], query: String?, method: HTTPMethod, headers: HTTPHeaders,
         body: HTTPBody?, trailers: HTTPHeaders?, cookies: [String: String]?, connectionProtocol: String?) {
        self.path = path
        self.query = query
        self.method = method
        self.headers = headers
        self.body = body
        self.trailers = trailers
        self.connectionProtocol = connectionProtocol
        self.cookies = cookies ?? getRequestCookies(headers: headers)
    }

    public func receivedTrailers() async throws -> HTTPHeaders { trailers ?? .init() }
    public func collectBody(upTo limit: Int) async throws -> HTTPBody {
        try boundedBody(body, limit: limit)
    }
}

extension HTTPResponse {
    public func collectBody(upTo limit: Int) async throws -> HTTPBody {
        try boundedBody(body, limit: limit)
    }
}

private func boundedBody(_ body: HTTPBody?, limit: Int) throws -> HTTPBody {
    guard limit >= 0 else { throw HTTPBodyStreamError.invalidLimit }
    let value = body ?? HTTPBody()
    guard value.count <= limit else { throw HTTPBodyStreamError.limitExceeded }
    guard !Task.isCancelled else { throw HTTP1Connection.Failure.cancelled }
    return value
}
#endif
