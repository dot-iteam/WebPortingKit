#if !hasFeature(Embedded)
import Foundation
#endif

/// An HTTP response produced by middleware or a route handler.
public struct HTTPResponse: Sendable {
    #if !hasFeature(Embedded)
    var connectionUpgrade: HTTPConnectionUpgrade?
    #endif
    /// Response status code.
    public var status: HTTPResponseStatus

    /// Response headers.
    public var headers: HTTPHeaders

    /// Response body bytes, if any.
    private enum Content: Sendable {
        case bytes(HTTPBody)
        #if !hasFeature(Embedded)
        case stream(HTTPBodyStream)
        #endif
    }
    private var content: Content?
    public var body: HTTPBody? {
        get { if case .bytes(let value) = content { return value }; return nil }
        set { content = newValue.map(Content.bytes) }
    }

    #if !hasFeature(Embedded)
    /// Setting a stream replaces buffered content, and vice versa.
    public var bodyStream: HTTPBodyStream? {
        get { if case .stream(let value) = content { return value }; return nil }
        set { content = newValue.map(Content.stream) }
    }
    #endif

    /// Response trailers, if any.
    public var trailers: HTTPHeaders?

    /// Creates an empty `200 OK` response.
    public init() {
        self.status = .ok
        self.headers = HTTPHeaders()
        self.body = nil
        self.trailers = nil
    }

    /// Creates a response with status, headers, and optional body.
    public init(status: HTTPResponseStatus = .ok, headers: HTTPHeaders = HTTPHeaders(), body: HTTPBody? = nil) {
        self.status = status
        self.headers = headers
        self.body = body
        self.trailers = nil
    }

    /// Creates a response with a buffered byte array. An empty array is an empty body.
    public init(status: HTTPResponseStatus = .ok, headers: HTTPHeaders = .init(), bytes: [UInt8]?) {
        self.init(status: status, headers: headers, body: bytes.map { HTTPBody(bytes: $0) })
    }

    /// Buffered bytes. Use `collectBytes(upTo:)` to read a streamed body.
    public var bytes: [UInt8]? {
        get { body?.bytes }
        set { body = newValue.map { HTTPBody(bytes: $0) } }
    }

    #if !hasFeature(Embedded)
    public init(status: HTTPResponseStatus = .ok, headers: HTTPHeaders = .init(), stream: HTTPBodyStream) {
        self.init(status: status, headers: headers)
        self.bodyStream = stream
    }
    #endif

    /// Creates a redirect response and sets the `Location` header.
    ///
    /// - Parameters:
    ///   - location: The redirect target.
    ///   - status: The redirect status. Defaults to `302 Found`.
    ///   - headers: Additional response headers.
    public init(redirect location: String, status: HTTPResponseStatus = .found, headers: HTTPHeaders = HTTPHeaders()) {
        self.init(status: status, headers: headers)
        self.headers.replaceOrAdd(name: "location", value: location)
    }

    #if !hasFeature(Embedded)
    /// Creates a redirect response and sets the `Location` header from `URL`.
    public init(redirect location: URL, status: HTTPResponseStatus = .found, headers: HTTPHeaders = HTTPHeaders()) {
        self.init(redirect: location.absoluteString, status: status, headers: headers)
    }
    #endif

    /// Updates this response to a redirect and replaces the `Location` header.
    public mutating func redirect(to location: String, status: HTTPResponseStatus = .found) {
        self.status = status
        self.headers.replaceOrAdd(name: "location", value: location)
    }

    #if !hasFeature(Embedded)
    /// Updates this response to a redirect and replaces the `Location` header from `URL`.
    public mutating func redirect(to location: URL, status: HTTPResponseStatus = .found) {
        redirect(to: location.absoluteString, status: status)
    }
    #endif
}
