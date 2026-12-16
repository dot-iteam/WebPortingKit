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
    var response = HTTPResponse(status: status, headers: headers, body: tryGetHTTPBody(data: data()))
    response.headers.replaceOrAdd(name: "content-type", value: type)
    return response
}
/// Creates a response from optional data and sets its `Content-Type`.
///
/// - Parameters:
///   - status: Response status. Defaults to `200 OK`.
///   - type: The response `Content-Type` value.
///   - headers: Initial response headers.
///   - data: Closure that returns response body data.
public func httpContent(status: HTTPResponseStatus = .ok, type: HTTPMimeType, headers: HTTPHeaders = HTTPHeaders(), data: () -> Data?) -> HTTPResponse {
    var response = HTTPResponse(status: status, headers: headers, body: tryGetHTTPBody(data: data()))
    response.headers.replaceOrAdd(name: "content-type", value: type.contentType)
    return response
}


/// Encodes `value` as JSON and returns an HTTP response.
///
/// If encoding fails, the response body is `nil` but the JSON content type is still set.
public func json<T: Encodable>(_ value: T, status: HTTPResponseStatus = .ok, headers: HTTPHeaders = HTTPHeaders()) -> HTTPResponse {
    let encoder = JSONEncoder()
    let encoded = try? encoder.encode(value)
    var response = HTTPResponse(
        status: status,
        headers: headers,
        body: tryGetHTTPBody(data: encoded)
    )
    response.headers.replaceOrAdd(name: "content-type", value: "application/json; charset=utf-8")
    return response
}

/// Encodes the result of `content` as JSON and returns an HTTP response.
public func json<T: Encodable>(status: HTTPResponseStatus = .ok, headers: HTTPHeaders = HTTPHeaders(), content: () -> T) -> HTTPResponse {
    return json(content(), status: status, headers: headers)
}
#endif
