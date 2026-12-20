# Getting Started

Create an application, register routes, and run a native OS-backed server.

## Overview

A WebPortingKit application has three layers:

1. ``HTTPApplication`` stores a routing handler.
2. ``DefaultHTTPRoutingHandler`` matches requests to middleware, exact routes, prefix routes, and a not-found route.
3. ``HTTPServer`` uses native OS networking and WPK-owned codecs to produce framework-owned HTTP values.

## Set up a package

Create a `MyServer` directory next to the `WebPortingKit` checkout. Save this manifest as `MyServer/Package.swift`.

```swift
// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "MyServer",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../WebPortingKit")],
    targets: [
        .executableTarget(
            name: "MyServer",
            dependencies: [.product(name: "WebPortingKit", package: "WebPortingKit")]
        )
    ]
)
```

## Run the application

Save this application as `MyServer/Sources/MyServer/Service.swift`. See <doc:PlatformSupport> for the toolchain requirements and Embedded build commands.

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
            try await request.collectBytes(upTo: 4096)
        }

        let server = HTTPServer(identity: .http, app: app)
        try await server.start(host: "127.0.0.1", port: 8080)
    }
}
```

From `MyServer`, run `swift run MyServer`. For Windows toolchain selection or an Embedded build, see <doc:PlatformSupport>. In another terminal, use `curl http://127.0.0.1:8080/health` to check the JSON response.

## Register Routes

Add the following routes inside `main()` before creating the server. Exact routes match a complete normalized path.

```swift
app.get("users", "profile") { request in
    json(["path": request.normalizedPath.joined(separator: "/")])
}
```

Prefix routes match a path prefix. This file-serving example requires standard Swift.

```swift
app.matchGet("assets") { request in
    await staticFile(request: request, from: "/var/www/public", pathPrefix: ["assets"])
}
```

## Return Responses

Routes can return `[UInt8]` or ``HTTPResponse`` directly, or mutate an ``HTTPContext``. Standard Swift also accepts Foundation `Data`.

```swift
app.get("json") { _ in
    json(["message": "ok"])
}

app.get("bytes") { _ in
    Array("payload".utf8)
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
