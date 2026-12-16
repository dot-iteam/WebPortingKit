# Requests and Responses

Work with normalized requests, simple response values, JSON helpers, redirects, headers, trailers, and cookies.

Use `collectBody(upTo:)` for network bodies in either mode. URL, Data and streams require standard Swift. Both application servers support HTTP/1.1 response trailers. See <doc:PlatformSupport>.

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

``httpContent(status:type:headers:data:)-(_,String,_,_)`` is useful when response data is optional.

```swift
let response = httpContent(status: .ok, type: "application/octet-stream") {
    maybeLoadBytes()
}
```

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
