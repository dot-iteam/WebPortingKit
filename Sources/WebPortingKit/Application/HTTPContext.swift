/// Mutable request/response state passed through middleware and routes.
public struct HTTPContext: Sendable {
    /// The incoming request.
    public let request: HTTPRequest

    /// The response being built for the request.
    public var response: HTTPResponse = .init()

    public init(request: HTTPRequest, response: HTTPResponse = .init()) {
        self.request = request
        self.response = response
    }
}
