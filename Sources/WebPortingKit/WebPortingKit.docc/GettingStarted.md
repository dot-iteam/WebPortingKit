# Getting Started

Create an application, register routes, and run a native OS-backed server.

## Overview

A WebPortingKit application has three layers:

1. ``HTTPApplication`` stores a routing handler.
2. ``DefaultHTTPRoutingHandler`` matches requests to middleware, exact routes, prefix routes, and a not-found route.
3. ``HTTPServer`` uses native OS networking and WPK-owned codecs to produce framework-owned HTTP values.

The following application works in every supported build. See <doc:PlatformSupport> for details.

```swift
import WebPortingKit

@main
struct Service {
    static func main() async throws {
        var app = HTTPApplication()

        app.get("health") { _ in
            json(["status": "ok"])
        }

        app.post("echo", maximumBodySize: 4096) { request in
            let body = try await request.collectBody(upTo: 4096)
            return HTTPResponse(status: .created, body: body)
        }

        let server = HTTPServer(identity: .http, app: app)
        try await server.start(host: "127.0.0.1", port: 8080)
    }
}
```

## Register Routes

Add the following routes inside `main()` before creating the server. Exact routes match a complete normalized path.

```swift
app.get("users", "profile") { request in
    json(["path": request.normalizedPath])
}
```

Prefix routes match a path prefix. This file-serving example requires standard Swift.

```swift
app.matchGet("assets") { request in
    await staticFile(request: request, from: "/var/www/public", pathPrefix: ["assets"])
}
```

## Return Responses

Routes can return ``HTTPResponse`` directly, return `Data` in standard Swift, or mutate an ``HTTPContext`` depending on the overload you choose.

```swift
app.get("json") { _ in
    json(["message": "ok"])
}

app.get("bytes") { _ in
    HTTPResponse(body: HTTPBody(string: "payload"))
}

app.get("manual") { context in
    context.response.status = .accepted
    context.response.headers.add(name: "x-route", value: "manual")
}
```

## Stop and Restart

The start call suspends until shutdown. Call ``HTTPServer/stop()`` from another task after the listener has started. Once shutdown completes, the same server can start again.

## Next Steps

- Decode JSON and forms with <doc:BodyDecoding>.
- Serve assets with <doc:StaticAndEmbeddedResources>.
- Add TLS with <doc:TLSAndServerLifecycle>.
