/// Property wrapper that captures request cookies from HTTP headers.
public struct HTTPRequestCookieCapture: Sendable {
    /// Parsed cookie name/value pairs.
    public var wrappedValue: [String: String]

    /// Creates a cookie capture from request headers.
    ///
    /// The supplied `wrappedValue` is ignored; cookies are parsed from `headers`.
    public init(wrappedValue: [String:String], headers: HTTPHeaders) {
        self.wrappedValue = getRequestCookies(headers: headers)
    }
}
