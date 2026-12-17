#if !hasFeature(Embedded)
import Foundation

/// Converts a validated wire target without interpreting an origin path as an authority.
func httpRequestURL(_ target: String) -> URL? {
    // A generic URI parser treats //segment as an authority. An explicit empty
    // authority preserves every path segment and the original percent escapes.
    URL(string: target.hasPrefix("//") ? "//" + target : target)
}
#endif


#if hasFeature(Embedded)
func requestQuery(_ target: String) -> String? {
    guard let start = target.firstIndex(of: "?") else { return nil }
    return String(target[target.index(after: start)...])
}
#endif

extension HTTPRequest {
    /// Builds a buffered request from an HTTP target and an optional byte array.
    public init?(
        target: String, method: HTTPMethod, headers: HTTPHeaders = .init(),
        bytes: [UInt8]?, trailers: HTTPHeaders? = nil, cookies: [String: String]? = nil,
        connectionProtocol: String? = nil
    ) {
        self.init(target: target, method: method, headers: headers, body: bytes.map { HTTPBody(bytes: $0) },
                  trailers: trailers, cookies: cookies, connectionProtocol: connectionProtocol)
    }

    /// Builds a buffered request from an HTTP origin-form target or OPTIONS asterisk.
    /// Invalid targets and malformed UTF-8 path components return nil.
    public init?(
        target: String, method: HTTPMethod, headers: HTTPHeaders = .init(),
        body: HTTPBody? = nil, trailers: HTTPHeaders? = nil, cookies: [String: String]? = nil,
        connectionProtocol: String? = nil
    ) {
        guard let parsed = try? HTTP1RequestTarget(target, method: method) else { return nil }
        switch parsed {
        case .origin, .asterisk: break
        case .absolute, .authority: return nil
        }
        #if hasFeature(Embedded)
        guard let path = requestPath(target) else { return nil }
        self.init(path: path, query: requestQuery(target), method: method, headers: headers,
                  body: body, trailers: trailers, cookies: cookies, connectionProtocol: connectionProtocol)
        #else
        guard requestPath(target) != nil, let url = httpRequestURL(target) else { return nil }
        self.init(url: url, method: method, headers: headers, body: body, trailers: trailers,
                  cookies: cookies, connectionProtocol: connectionProtocol)
        #endif
    }
}
