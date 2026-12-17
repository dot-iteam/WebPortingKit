# Routing and Middleware

Use exact routes, prefix routes, middleware, and custom not-found handling to shape request flow.

## Overview

``DefaultHTTPRoutingHandler`` routes in this order:

1. Look up an exact route for the request method and normalized path.
2. Look up an exact any-method endpoint.
3. Look up the first prefix route for the request method.
4. Run registered middleware.
5. Invoke the matched route or the not-found handler.
6. Return ``HTTPRoutingDecision/respond`` or ``HTTPRoutingDecision/drop``.

Exact routes take precedence over prefix routes. Middleware runs in registration order for matched routes and unmatched requests.

## Path decoding

The default router, transport policy and route body limits use the same path components. The router splits on literal slashes before percent decoding, excludes the query, and lowercases components for matching. For example, `/Users/a%2Fb?sort=name` matches `app.get("users", "a/b")`. An encoded slash stays inside one component. A plus sign remains a plus in a path.

An invalid UTF-8 path cannot select an application route. The HTTP/1 application server returns 400 before middleware runs. Use `request.path` for the decoded values with their original case, and `request.normalizedPath` for routing comparisons.

## Exact Routes

Register exact routes with method-specific helpers on ``HTTPApplication``.

```swift
app.get("posts") { _ in
    json(["items": [String]()])
}

app.post("posts") { request in
    HTTPResponse(status: .created)
}
```

Use ``DefaultHTTPRoutingHandler/method(method:path:maximumBodySize:route:)-(_,_,_,HTTPRequestHandlerClosure)`` when you are building or testing a router directly.

```swift
var router = DefaultHTTPRoutingHandler(maximumBodySize: 64 * 1024)
router.method(method: .GET, path: ["admin"], maximumBodySize: 8 * 1024) { context in
    context.response.status = .accepted
}
```

## Prefix Routes

Prefix routes are useful when a route owns every subpath below a prefix.

```swift
app.matchGet("api", "v1") { request in
    json(["matchedPath": request.path])
}
```

A request for `/api/v1/users/42` matches the route above.

## Middleware

Middleware can authenticate, attach context, add headers, block a request, or close the connection.

```swift
app.middleware { context in
    guard context.request.headers.first(name: "authorization") != nil else {
        context.response.status = .unauthorized
        return .respond
    }
    return .next
}
```

Use ``HTTPRequest/context`` for per-request data that later middleware or routes need.

```swift
struct User: Sendable {
    let id: String
}

app.middleware { context in
    await context.request.context.set(User(id: "123"), as: User.self)
    return .next
}

app.get("me") { request in
    let user = await request.context.get(User.self)
    return json(["id": user?.id ?? "anonymous"])
}
```

When several values use the same Swift type, use named keys such as `RequestContextKey<String>("session.user")` with `set(_:for:)` and `get(_:)`. Named keys work in either Swift mode.

## Body Limits

Set an application-wide limit on the router, and narrower limits on routes that accept small payloads. The effective limit is the smaller of the two.

```swift
var router = DefaultHTTPRoutingHandler(maximumBodySize: 16 * 1024 * 1024)
router.method(method: .POST, path: ["profile"], maximumBodySize: 64 * 1024) { context in
    context.response.status = .ok
}
```

When a body exceeds the effective limit, the server returns `413 Payload Too Large` with an empty body.

## Not Found

A custom not-found handler can set headers and body. The router always forces the final status to `404 Not Found`.

```swift
app.notFound { _ in
    HTTPResponse(body: HTTPBody(string: "Missing"))
}
```
