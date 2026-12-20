# WebPortingKit

Build an HTTP server with Swift 6.4 using the same application, routes and byte arrays on macOS, Linux and Windows. Standard Swift supports HTTP/1, HTTP/2, TLS and streaming. Embedded Swift on Linux and Windows serves one buffered HTTP/1 request per connection.

[![Swift](https://img.shields.io/badge/Swift-6.4-orange.svg)](https://swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-macOS%20%7C%20Linux%20%7C%20Windows-blue.svg)](https://swift.org)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

## Before you build

Install Swift 6.4 and check `swift --version`. On Linux and Windows, run `zig version` in the same shell you use for SwiftPM.

| Platform | Standard Swift | Additional Embedded requirements |
| --- | --- | --- |
| macOS 14+ | Swift toolchain and Apple SDK. No Zig needed. | Unsupported |
| Linux, ARM64 or x86-64 | Zig 0.17.0+ on `PATH` and OpenSSL 3 development libraries (`libssl-dev` on Debian or Ubuntu) | Use a matching host toolchain with Embedded concurrency archives. The Docker checks use Swift 6.4.3. |
| Windows 11 or Server 2022+, ARM64 or x64 | Zig 0.17.0+ on `PATH` in a matching Visual Studio developer shell. Install MSVC C++ tools and the Windows SDK. | [Prepare the Windows Embedded SDK and Unicode library once](WINDOWS.md#embedded-swift). |

SwiftPM runs the package’s build-tool plugin automatically when building a target that depends on WebPortingKit. It compiles the Zig bindings for Linux or Windows and keeps generated files under the build directory. You do not need to add a plugin to your target, copy native files, or run a separate Zig command. WebPortingKit enables SwiftPM’s `experimentalCGen` feature in its own manifest.

## Quick start

### 1. Create a consuming package

Create a directory named `MyServer` alongside this `WebPortingKit` checkout. Save the following as `MyServer/Package.swift`.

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

For an existing project, add the package dependency and the product dependency to your executable target. For a remote dependency, replace the local path declaration with `.package(url: "https://github.com/dot-iteam/WebPortingKit.git", revision: "<commit>")`. Replace `<commit>` with a published revision containing the build plugins. Commit the application’s `Package.resolved` for reproducible builds.

### 2. Register two routes

Save this as `MyServer/Sources/MyServer/Service.swift`. If you started from a SwiftPM executable template, remove its generated entry point so there is only one `@main`.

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

### 3. Start the server

From `MyServer`, run `swift run MyServer`. The start call suspends while the server listens on loopback.

If Windows reports a missing MSVC header such as `setjmp.h`, run `swift package wpk-build --product MyServer` in your Visual Studio developer shell and launch the executable printed as `WPK_BUILD_ARTIFACT`. See [Windows toolchain selection](WINDOWS.md#toolchain-selection).

From a second terminal, check both endpoints. In Windows PowerShell use `curl.exe` for these commands.

```sh
curl -i http://127.0.0.1:8080/health
curl -i --data-binary 'hello' http://127.0.0.1:8080/echo
```

Expect HTTP 200 with `{"status":"ok"}` and HTTP 200 with `hello`. A 4,097-byte POST to `/echo` should return 413. Press Ctrl+C in the server terminal to stop it.

The POST handler returns `[UInt8]` directly as `application/octet-stream`. Use `bytes.http(type:)` to set a content type or `HTTPResponse(status:bytes:)` for a custom status. Use `collectBytes(upTo:)` for bounded reads in both modes. The [API matrix](Sources/WebPortingKit/WebPortingKit.docc/PlatformSupport.md) lists which operations require standard Swift.

## Building a consuming package

Run builds from the directory containing **your** `Package.swift`. Use `swift build -c release` for a standard release build. For static Linux builds, follow the [matching SDK and OpenSSL instructions](LINUX_LINKING.md).

### Embedded Swift builds on Linux

Keep the same manifest and `Service.swift`. Use a separate scratch directory so that standard and Embedded build products remain independent.

```sh
swift package --scratch-path .build/embedded wpk-build --embedded --product MyServer --configuration release
.build/embedded/release/MyServer
```

The command plugin enables whole-module compilation and links the host toolchain’s Embedded concurrency and cooperative executor archives. A missing runtime archive indicates an incomplete or mismatched toolchain. SwiftPM options such as `--scratch-path` go before `wpk-build`. Plugin options go after it.

### Embedded Swift builds on Windows

Install the [concurrency profile](WINDOWS.md#embedded-swift). From `MyServer` in the matching Visual Studio developer shell, prepare the Unicode library once using the Swift source checkout for that release.

```powershell
swift package wpk-build --prepare-embedded --swift-source C:\src\swift
```

Build this or another consumer with the same toolchain and target. The per-user cache survives a clean checkout and `swift package clean`. Subsequent builds need only the installed SDK and tools.

```powershell
swift package wpk-build --embedded --product MyServer
```

Run the executable at the printed `WPK_BUILD_ARTIFACT` path. This helper compiles the selected executable’s Swift sources and WebPortingKit in one module. It does not reproduce arbitrary SwiftPM dependency graphs, resource processing or other plugins.

## Deployment and safety

The quick start uses unencrypted HTTP on loopback. For public traffic configure TLS in standard Swift or terminate TLS at a trusted proxy. Keep private keys out of the repository. The test certificates and verification bypasses used by loopback tests are for tests only.

In standard Swift, serve over TLS by swapping the identity.

```swift
let pair = SecureIdentityPair.pair(
    privateKey: .file("/etc/ssl/private/server-key.pem"),
    certificate: .file("/etc/ssl/certs/server-fullchain.pem")
)
let server = HTTPServer(identity: .secure(pair, mode: .negotiated1to2), app: app)
try await server.start(host: "0.0.0.0", port: 8443)
```

Set explicit connection limits, body budgets and deadlines before deploying. Keep blocking work off the cooperative executor. Review [error filtering](Sources/WebPortingKit/WebPortingKit.docc/ErrorFiltering.md) before exposing an endpoint and avoid returning raw internal errors.

### Connection, deadline and body budgets

The defaults accept at most **1 MiB per request body** and emit at most **64 MiB per response body**. Both are configurable independently. Routes can further reduce request limits. `maximumResponseChunkBytes` defaults to 64 KiB and controls individual producer chunks, not the whole response.

```swift
var limits = HTTPServerLimits()
limits.maximumConnections = 128
limits.idleTimeoutSeconds = 10
limits.requestTimeoutSeconds = 15
limits.responseTimeoutSeconds = 30
limits.shutdownGracePeriodSeconds = 5
limits.maximumRequestBodyBytes = 1024 * 1024
limits.maximumResponseBodyBytes = 64 * 1024 * 1024
let requestBytes = limits.totalRequestBodyByteLimit
let responseBytes = limits.totalResponseBodyByteLimit
let server = HTTPServer(app: app, limits: limits)
```

The example sets a per-listener connection limit of 128. The default is 256. Additional connections close before routing. Choose a limit based on memory per connection and the number of simultaneous handlers your application can sustain. Embedded Swift buffers each request, so 128 simultaneous 1 MiB uploads alone can consume 128 MiB before response buffers and other overhead.

Both modes enforce deadlines. Embedded Swift checks deadlines at phase transitions and roughly every 100 ms. Handlers must yield and cooperate with cancellation. These settings cannot guarantee a worst-case response time. See [Platform support](Sources/WebPortingKit/WebPortingKit.docc/PlatformSupport.md) for shutdown behavior.

The total getters describe body payload only, excluding headers, trailers, TLS and HTTP framing. The response budget includes every streaming chunk and resets for each response. Zero permits empty bodies. A buffered over-limit HTTP/1 response produces an empty 500. A streaming overflow closes HTTP/1 without a successful end marker. HTTP/2 aborts the offending stream. Producers are cancelled on failure. HEAD and bodyless statuses do not spend body bytes for suppressed content. These defaults change the previous 16 MiB request allowance and unlimited response body policy. Applications serving larger files must raise the response budget explicitly. Remove the obsolete `backend:` argument from existing initializers.

## Bounded streaming

In standard Swift, network bodies are single-consumer streams. Use `try await request.getForm(Type.self, upTo: limit)` or `collectBody(upTo:)` for bounded buffering. Static and bundle resources now stream from disk. Configure budgets and deadlines through `HTTPServerLimits`. See [Streaming and Lifecycle](Sources/WebPortingKit/WebPortingKit.docc/StreamingAndLifecycle.md) for ownership rules and breaking changes.

## Application guides

- [Getting started](Sources/WebPortingKit/WebPortingKit.docc/GettingStarted.md) and [full API documentation](https://docs.iteam.studio/docc/documentation/webportingkit)
- [Request body decoding](Sources/WebPortingKit/WebPortingKit.docc/BodyDecoding.md) and [static and in-memory resources](Sources/WebPortingKit/WebPortingKit.docc/StaticAndEmbeddedResources.md)
- [Live connection endpoints](Sources/WebPortingKit/WebPortingKit.docc/ConnectionEndpoints.md) and [HTTP and HTTPS listeners](Sources/WebPortingKit/WebPortingKit.docc/HTTPAndHTTPSPolicy.md)
- [Native HTTP transport](Sources/WebPortingKit/WebPortingKit.docc/NativeHTTPTransport.md), [Windows setup](WINDOWS.md) and the [HTTP/3 plan](HTTP3_WINDOWS_PLAN.md)
- [Migrating from NIO types](Sources/WebPortingKit/WebPortingKit.docc/TransportMigration.md) and [API changes](Sources/WebPortingKit/WebPortingKit.docc/MigrationAndChanges.md)

### HTTP/1 over a caller-supplied transport

Use the same SwiftPM product and `import WebPortingKit` in standard Swift and
Embedded Swift on Linux and Windows. The shared API includes `HTTP1Connection`,
`HTTP1Transport`, `HTTP1Request`, `HTTPResponse`, `HTTPBody`, and HTTP header
and status types. Your package dependency and application code stay the same.

```swift
import WebPortingKit

func echo(on transport: any HTTP1Transport) async throws {
    try await HTTP1Connection.serve(transport) { request in
        HTTPResponse(headers: ["Content-Type": "application/octet-stream"], body: request.body)
    }
}
```

`HTTP1Connection.serve` serves one HTTP/1.0 or HTTP/1.1 request, accepts chunked
request bodies and trailers, buffers up to 64 KiB of request body by default,
and writes a buffered response. The transport reads at most the requested
number of bytes and returns `nil` at EOF. Writes send the entire buffer or
throw. The caller supplies sockets and timeouts. The connection awaits
transport closure on success, errors, and cancellation.

Embedded `HTTPServer` serves one buffered HTTP/1 request per connection. TLS, HTTP/2 and streaming responses require the standard server.
Foundation-specific conveniences such as `HTTPBody(data:)` and
`HTTPResponse(redirect: URL)` are also available in standard Swift.
Use `HTTPBody(bytes:)` or `HTTPBody(string:)` for portable code.

## Validating this repository

Run the following from the **WebPortingKit checkout**. Use `swift test` for the local macOS suite. For Windows, follow the [test instructions](WINDOWS.md#standard-swift). With Docker running, use these scripts for Linux.

```sh
./Scripts/validate-linux.sh debug
./Scripts/validate-linux.sh release
./Scripts/validate-embedded-linux.sh debug
./Scripts/validate-embedded-linux.sh release
```

The scripts build a local image with Swift 6.4.3, Zig 0.17.0, OpenSSL development libraries and HTTP/2-capable curl on first use. The checkout is mounted read-only. Standard tests refresh the source snapshot in a dedicated Docker volume and reuse its build cache. Set `WPK_LINUX_VOLUME` only to a volume reserved for these tests. Use `WPK_LINUX_IMAGE` or `WPK_EMBEDDED_IMAGE` to select a compatible image. Set `WPK_EMBEDDED_PLATFORM=linux/amd64` to test that architecture.

Run `python3 Scripts/check-quick-start.py` to compile the README and DocC example in a temporary package and verify JSON, binary echo and rejection of oversized bodies. Add `--embedded` on Linux or a prepared Windows host to repeat those checks in Embedded Swift.

The Embedded checks run [ApplicationSmoke](Tools/ApplicationSmoke) and [HTTP1Smoke](Tools/HTTP1Smoke) as independent consumers. For a local load check, run `swift run` from `Tools/ApplicationSmoke` and `python3 Scripts/check-application-load.py` from the repository root in another terminal. The load check uses loopback port 18803 and the fixture’s short deadlines. Its timings do not predict production latency.

See the [source map](SOURCE_MAP.md), [implementation status](IMPLEMENTATION_STATUS.md), [quality review](QUALITY_REVIEW.md), [security review](SECURITY_REVIEW.md) and [protocol checks](PROTOCOL_QUALITY_REVIEW.md) for test scope, known limitations and reproduction steps.

## License

WebPortingKit is released under the [MIT license](LICENSE).
