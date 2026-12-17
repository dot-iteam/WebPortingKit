# Requests and Responses

Work with normalized requests, simple response values, JSON helpers, redirects, headers, trailers, and cookies.

Use `collectBody(upTo:)` for network bodies in either mode. `HTTPRequest(target:method:)` constructs a request from a string, and `request.query` exposes the encoded query. Foundation URL, Data and body streams require standard Swift. Both application servers support HTTP/1.1 response trailers. See <doc:PlatformSupport>.

## Requests

``HTTPRequest`` contains the URL, method, headers, streaming network body, parsed cookies, and request context. Consume EOF before retrieving network trailers.

```swift
app.get("inspect") { request in
    json([
        "method": request.method.rawValue,
        "path": request.path.joined(separator: "/"),
        "normalizedPath": request.normalizedPath.joined(separator: "/")
    ])
}
```

Use ``HTTPRequest/path`` when preserving case matters. Use ``HTTPRequest/normalizedPath`` for route-like comparisons.

## Responses

``HTTPResponse`` is a mutable value with status, headers, body, and optional trailers.

```swift
var response = HTTPResponse(status: .accepted)
response.headers.add(name: "x-job", value: "queued")
```

Use helpers for common response bodies.

```swift
let text = HTTPResponse(headers: ["Content-Type": "text/plain; charset=utf-8"], body: HTTPBody(string: "ok"))
let payload = json(["ok": true])
let empty = HTTPResponse(status: .noContent)
```

Routes and ordinary endpoints can return `[UInt8]` for an `application/octet-stream` response. Use `httpContent(status:type:headers:bytes:)` or the array’s `http(type:)` helper to set a content type.

```swift
let response = httpContent(status: .ok, type: .bin, bytes: { [0, 127, 255] })

app.get("bytes") { _ in
    [0, 127, 255]
}

app.endpoint("/echo", method: .POST, maximumBodySize: 4096) { request in
    try await request.collectBytes(upTo: 4096)
}
```

Use `HTTPResponse(status:headers:bytes:)` for a custom response and `response.bytes` to inspect or replace buffered bytes. An empty array represents an empty body. The optional property is nil for a stream. Use `collectBytes(upTo:)` to read a network request or a streamed response.

## Redirects

Create redirects directly or mutate an existing response.

```swift
let created = HTTPResponse(redirect: "/login", status: .seeOther)

var response = HTTPResponse()
response.redirect(to: "https://example.com/login")
```

The redirect helpers set status and replace the `Location` header together.

## Cookies

Request cookies are parsed from all `Cookie` headers into ``HTTPRequest/cookies``.

```swift
app.get("theme") { request in
    json(["theme": request.cookies["theme"] ?? "system"])
}
```

Add response cookies through ``ResponseCookie``.

```swift
var response = HTTPResponse(status: .ok)
response.headers.add(cookie: ResponseCookie(
    name: "session",
    value: "abc123",
    options: .httpOnly, .secure, .sameSite(.lax), .path("/")
))
```

Cookie names and values are validated before `Set-Cookie` is added. Invalid values are omitted instead of producing unsafe headers.

## Trailers

Route wrappers preserve trailers when a route returns a response with trailers. Use trailers for protocol-level metadata only when clients are known to support them.

## Body ownership

Request and response bodies use ``HTTPBody``, not NIO buffers. Construct a body with `HTTPBody(data:)`, `HTTPBody(string:)`, or `HTTPBody(bytes:)`; read its Foundation bytes through `.data`. See <doc:TransportMigration> for all API replacements.
