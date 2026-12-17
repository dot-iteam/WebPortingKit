/// Creates a response from an optional buffered body and sets its content type.
#if !hasFeature(Embedded)
@_disfavoredOverload
#endif
public func httpContent(
    status: HTTPResponseStatus = .ok, type: String, headers: HTTPHeaders = .init(), body: () -> HTTPBody?
) -> HTTPResponse {
    var response = HTTPResponse(status: status, headers: headers, body: body())
    response.headers.replaceOrAdd(name: "content-type", value: type)
    return response
}

/// Creates a response from an optional buffered body and a registered MIME type.
#if !hasFeature(Embedded)
@_disfavoredOverload
#endif
public func httpContent(
    status: HTTPResponseStatus = .ok, type: HTTPMimeType, headers: HTTPHeaders = .init(), body: () -> HTTPBody?
) -> HTTPResponse {
    httpContent(status: status, type: type.contentType, headers: headers, body: body)
}

/// Creates a response from an optional byte array and sets its content type.
@_disfavoredOverload
public func httpContent(
    status: HTTPResponseStatus = .ok, type: String, headers: HTTPHeaders = .init(), bytes: () -> [UInt8]?
) -> HTTPResponse {
    httpContent(status: status, type: type, headers: headers, body: { bytes().map { HTTPBody(bytes: $0) } })
}

/// Creates a response from an optional byte array and a registered MIME type.
@_disfavoredOverload
public func httpContent(
    status: HTTPResponseStatus = .ok, type: HTTPMimeType, headers: HTTPHeaders = .init(), bytes: () -> [UInt8]?
) -> HTTPResponse {
    httpContent(status: status, type: type.contentType, headers: headers, bytes: bytes)
}

extension Array where Element == UInt8 {
    /// Wraps these bytes in a successful HTTP response.
    public func http(type: String = "application/octet-stream") -> HTTPResponse {
        httpContent(type: type, bytes: { self })
    }

    /// Wraps these bytes in a successful response with a registered MIME type.
    public func http(type: HTTPMimeType) -> HTTPResponse {
        http(type: type.contentType)
    }
}

extension HTTPBody {
    /// Returns this body as a successful HTTP response.
    public func http(type: String = "application/octet-stream") -> HTTPResponse {
        httpContent(type: type, body: { self })
    }

    /// Returns this body as a successful response with a registered MIME type.
    public func http(type: HTTPMimeType) -> HTTPResponse {
        httpContent(type: type, body: { self })
    }
}

#if !hasFeature(Embedded)
import Foundation

func tryGetHTTPBody(data: Data?) -> HTTPBody? {
    guard let data else {
        return nil
    }
    return HTTPBody(data: data)
}

/// Creates a response from optional data and sets its `Content-Type`.
///
/// - Parameters:
///   - status: Response status. Defaults to `200 OK`.
///   - type: The response `Content-Type` value.
///   - headers: Initial response headers.
///   - data: Closure that returns response body data.
public func httpContent(status: HTTPResponseStatus = .ok, type: String, headers: HTTPHeaders = HTTPHeaders(), data: () -> Data?) -> HTTPResponse {
    httpContent(status: status, type: type, headers: headers, body: { tryGetHTTPBody(data: data()) })
}
/// Creates a response from optional data and sets its `Content-Type`.
///
/// - Parameters:
///   - status: Response status. Defaults to `200 OK`.
///   - type: The response `Content-Type` value.
///   - headers: Initial response headers.
///   - data: Closure that returns response body data.
public func httpContent(status: HTTPResponseStatus = .ok, type: HTTPMimeType, headers: HTTPHeaders = HTTPHeaders(), data: () -> Data?) -> HTTPResponse {
    httpContent(status: status, type: type, headers: headers, body: { tryGetHTTPBody(data: data()) })
}


/// Encodes `value` as JSON and returns an HTTP response.
///
/// If encoding fails, the response body is `nil` but the JSON content type is still set.
public func json<T: Encodable>(_ value: T, status: HTTPResponseStatus = .ok, headers: HTTPHeaders = HTTPHeaders()) -> HTTPResponse {
    let encoder = JSONEncoder()
    let encoded = try? encoder.encode(value)
    return httpContent(status: status, type: "application/json; charset=utf-8", headers: headers,
                       body: { tryGetHTTPBody(data: encoded) })
}

/// Encodes the result of `content` as JSON and returns an HTTP response.
public func json<T: Encodable>(status: HTTPResponseStatus = .ok, headers: HTTPHeaders = HTTPHeaders(), content: () -> T) -> HTTPResponse {
    return json(content(), status: status, headers: headers)
}
#endif
