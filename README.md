# WebPortingKit

An HTTP framework with owned request/response types and OS-native transports: routing, request/response helpers, typed body decoding, safe asset serving, conditional caching, cookies, and TLS.

[![Swift](https://img.shields.io/badge/Swift-6.4-orange.svg)](https://swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-macOS%20%7C%20Linux%20%7C%20Windows-blue.svg)](https://swift.org)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

WebPortingKit has no external Swift package dependencies. It implements HTTP/1, HTTP/2, and HPACK directly, using Network.framework and Security on Apple platforms, POSIX sockets with system OpenSSL on Linux, and Winsock with Schannel on Windows. Foundation and Dispatch remain Swift toolchain libraries.

**Breaking API migration:** NIO HTTP types are replaced by owned types, and `ByteBuffer` bodies become `HTTPBody`. Public channel-handler types have been removed. See [Framework-Owned HTTP Types](Sources/WebPortingKit/WebPortingKit.docc/TransportMigration.md) for replacements and memory tradeoffs.

## Features

- **Routing & middleware** — exact and prefix routes, async route closures, and a middleware chain (`.next` / `.respond` / `.drop`).
- **Servers** — plain HTTP/1.1, or HTTPS over HTTP/1.1, HTTP/2, or ALPN negotiation, with restartable lifecycle and request body-size limits.
- **Typed body decoding** — one call, `try await request.getForm(_:upTo:)`, decodes JSON, `application/x-www-form-urlencoded`, and `multipart/form-data` into a `Decodable` model. Multipart file parts map directly to `Data`, `MultipartFile`, `[Data]`, or `[MultipartFile]` properties; scalars are coerced lazily so `"01234"` stays a `String`.
- **Asset serving** — `staticFiles`, `bundleResource`, and `embeddedResource` with path-traversal protection, symlink containment, off-event-loop I/O, and MIME detection.
- **Conditional caching** — `Last-Modified`, `ETag`, and `Cache-Control` helpers with `304 Not Modified` support.
- **Cookies, redirects, and header helpers** with injection-safe serialization.
- **Error filtering** — allow custom error types or public messages, block sensitive errors, and return readable fallback responses.

## Installation

Add the package to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/iteam-studio/WebPortingKit.git", from: "0.1.0")
]
```

Then add `WebPortingKit` to your target’s dependencies.

## Quick Start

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

The [application consumer](Tools/ApplicationSmoke) uses this API on macOS, Linux and Windows in standard Swift and on Linux and Windows in Embedded Swift. It needs no conditional imports or platform checks. See [API availability](Sources/WebPortingKit/WebPortingKit.docc/PlatformSupport.md) for the limits of each mode.

Routes and endpoints can return `[UInt8]` for an `application/octet-stream` response. Call `bytes.http(type:)` to set a content type, or use `HTTPResponse(status:bytes:)` for a custom status. Use `collectBytes(upTo:)` to read a request or response within a byte limit. Bounded form fields, multipart parts, and in-memory resources also work without Foundation.

In standard Swift, serve over TLS by swapping the identity.

```swift
let pair = SecureIdentityPair.pair(
    privateKey: .file("/etc/ssl/private/server-key.pem"),
    certificate: .file("/etc/ssl/certs/server-fullchain.pem")
)
let server = HTTPServer(identity: .secure(pair, mode: .negotiated1to2), app: app)
try await server.start(host: "0.0.0.0", port: 8443)
```

## Documentation

Full API reference and articles (Getting Started, Routing, Body Decoding, Static & Embedded Resources, Caching, TLS, Best Practices, and a tutorial) are hosted here:

**https://docs.iteam.studio/docc/documentation/webportingkit**

## Changes and Migration

See [Migration and Recent Changes](Sources/WebPortingKit/WebPortingKit.docc/MigrationAndChanges.md) for the current workspace changes and before/after examples.

The old cache names `HTTPCacheValidation`, `add(cacheValidation:cacheControl:)`, `httpCacheHeaders(validation:cacheControl:)`, and `isNotModified(request:validation:)` were replaced by `HTTPCacheValidators` and the `cacheValidators:` / `validators:` labels. There are no compatibility aliases or compiler-marked deprecations. The implementation partitioning preserves existing public type names and signatures.

[Error Filtering](Sources/WebPortingKit/WebPortingKit.docc/ErrorFiltering.md) explains debug/release defaults, custom allow/block rules, and `HTTPPublicError` / `HTTPSensitiveError`.

[Partitioning Review](PARTITIONING_REVIEW.md) records an earlier implementation review. [Source Map](SOURCE_MAP.md) and [Implementation Status](IMPLEMENTATION_STATUS.md) describe the current structure and validation. [Hardening Review](HARDENING_REVIEW.md) documents the broader security review's limits.

## Requirements

- Swift 6.4+
- macOS, Linux, or Windows 11 / Windows Server 2022 for the Windows native transport
- Native TLS on Linux requires OpenSSL development headers and libraries (`libssl-dev` on Debian/Ubuntu)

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

### Embedded Swift builds on Linux

Build in Embedded mode using the Linux Swift 6.4.3 toolchain and the checkout’s
build helper. It supplies whole-module compilation and links the toolchain’s
Embedded concurrency and cooperative executor archives. Transport operations
should suspend while waiting for I/O so other tasks can run.

```sh
../WebPortingKit/Scripts/build-embedded-linux.sh --product MyServer -c release
```

The Docker checks run both [ApplicationSmoke](Tools/ApplicationSmoke) and [HTTP1Smoke](Tools/HTTP1Smoke). From this repository, run the Embedded build in Docker.

```sh
./Scripts/validate-embedded-linux.sh debug
./Scripts/validate-embedded-linux.sh release
```

For a local load check, start `swift run --package-path Tools/ApplicationSmoke` and run `python3 Scripts/check-application-load.py` in another terminal. The check targets the fixture on loopback port 18803. It times 128 health requests with partial requests in flight, fills the fixture’s 64 connection slots, and verifies recovery after idle expiry. Treat the timings as local measurements. The fixture uses one-second deadlines and a cancellation probe for testing.

Set `WPK_EMBEDDED_PLATFORM=linux/amd64` to select that Docker platform or
`WPK_EMBEDDED_IMAGE` to override the official `swift:6.4.3-noble` image.

### Windows validation and build setup

See the [Windows build guide](WINDOWS.md) for Winsock, Schannel, the Embedded SDK, and loopback checks.

### Linux validation from macOS

With Docker running, execute both configurations from this package directory:

```sh
./Scripts/validate-linux.sh debug
./Scripts/validate-linux.sh release
```

The runner builds a validation image from `swift:6.4.3-noble` with curl and OpenSSL development headers on first use. It mounts this package read-only and copies it into the dedicated `webportingkit-linux-validation` Docker volume. Source snapshots are refreshed for each run; dependency and build caches persist in that volume. Concurrent invocations wait for the volume lock.

Set `WPK_LINUX_IMAGE` to a compatible image tag or digest and `WPK_LINUX_VOLUME` to a separate dedicated volume when comparing toolchains. These runs validate Linux on the selected architecture; they include native TLS/HTTP/2 integration tests and do not replace macOS tests or static-link verification.

If your Swift image does not include curl, build a local validation image first (this example uses an already downloaded `swift:latest`):

```sh
docker build -t webportingkit-swift-validation:latest - <<'DOCKERFILE'
FROM swift:latest
RUN apt-get update && apt-get install -y --no-install-recommends curl libssl-dev make && rm -rf /var/lib/apt/lists/*
DOCKERFILE
WPK_LINUX_IMAGE=webportingkit-swift-validation:latest ./Scripts/validate-linux.sh debug
WPK_LINUX_IMAGE=webportingkit-swift-validation:latest ./Scripts/validate-linux.sh release
```

Linux TLS integration tests require `/usr/bin/curl` with HTTP/2 support. They use an independent client to check TLS responses and ALPN negotiation, with certificate verification bypassed only for the self-signed loopback fixture. Apple platforms continue to use URLSession for these tests.

## License

WebPortingKit is released under the MIT license. See [LICENSE](LICENSE) for details.

## Bounded streaming

In standard Swift, network bodies are single-consumer streams. Use `try await request.getForm(Type.self, upTo: limit)` or `collectBody(upTo:)` for bounded buffering. Static and bundle resources now stream from disk. Configure budgets and deadlines through `HTTPServerLimits`. See [Streaming and Lifecycle](Sources/WebPortingKit/WebPortingKit.docc/StreamingAndLifecycle.md) for ownership rules and breaking changes.

### Native transport and Linux linking

`HTTPServer(app: app)` uses the native backend by default. In standard Swift, HTTP/1.1 supports persistent connections and ordered pipelining; TLS supports HTTP/1.1, HTTP/2, and ALPN negotiation. See [Native HTTP Transport](Sources/WebPortingKit/WebPortingKit.docc/NativeHTTPTransport.md) for bounds and protocol limitations.

Linux consumers support dynamic Swift runtime + glibc or fully static Swift runtime + musl. Static TLS requires OpenSSL archives compiled for the matching musl target. The [Linux linking guide](LINUX_LINKING.md) documents reproducible builds and ELF checks.

The [source map](SOURCE_MAP.md) lists the functional directory tree. HTTP values, framing, streams, routing, TLS, OS transports, and file resources have separate implementation files.

## Quality validation

See [QUALITY_REVIEW.md](QUALITY_REVIEW.md) for regression fixes, platform results and remaining sanitizer findings. Per-file function inventories are in [macOS coverage](Reports/coverage-macos.md) and [Linux coverage](Reports/coverage-linux.md). Repeat concurrency and cancellation tests with `bash Scripts/stress-native.sh 20`.

See [SECURITY_REVIEW.md](SECURITY_REVIEW.md) for the latest leak investigation, security fixes, and sanitizer baseline limitations.

See [PROTOCOL_QUALITY_REVIEW.md](PROTOCOL_QUALITY_REVIEW.md) for current conformance results and explicit exceptions, coverage-guided fuzzing, refreshed sanitizer/coverage results, and both Linux linking modes on ARM64 and x86_64.

### Connection, deadline and body budgets

The defaults accept at most **1 MiB per request body** and emit at most **64 MiB per response body**. Both are configurable independently; routes can further reduce request limits. `maximumResponseChunkBytes` defaults to 64 KiB and controls individual producer chunks, not the whole response.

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

The total getters describe body payload only, excluding headers, trailers, TLS and HTTP framing. The response budget includes every streaming chunk and resets for each response. Zero permits empty bodies. A buffered over-limit HTTP/1 response produces an empty 500; a streaming overflow closes HTTP/1 without a successful end marker. HTTP/2 aborts the offending stream. Producers are cancelled on failure. HEAD and bodyless statuses do not spend body bytes for suppressed content. These defaults change the previous 16 MiB request allowance and unlimited response body policy; applications serving larger files must raise the response budget explicitly. Remove the obsolete `backend:` argument from existing initializers.

## Closure and live connection endpoints

`HTTPApplication.endpoint` accepts response closures or closures returning `HTTPEndpointResult` to choose an HTTP response or a live connection. `connectionEndpoint` negotiates an HTTP/1.1 upgrade or HTTP/2 extended CONNECT and supplies asynchronous, bounded reads and writes. Use `method: .CONNECT` for HTTP/2 or `method: nil` for both. See [Connection endpoints](Sources/WebPortingKit/WebPortingKit.docc/ConnectionEndpoints.md) for examples and lifecycle rules. Generic live streams are supported; WebSocket framing remains unimplemented.

## One application over HTTP and HTTPS

Use `HTTPServer(configuration:app:)` with `HTTPServerConfiguration` to run HTTP and HTTPS listeners together. The default policy redirects HTTP to HTTPS; central endpoint overrides can require HTTPS, allow HTTP, or allow HTTP only while HTTPS is unavailable. HTTP and HTTPS ports default to 80/443 and are configurable. See [HTTP and HTTPS policy](Sources/WebPortingKit/WebPortingKit.docc/HTTPAndHTTPSPolicy.md) for configuration, certificate-expiry behavior, and lifecycle rules.
