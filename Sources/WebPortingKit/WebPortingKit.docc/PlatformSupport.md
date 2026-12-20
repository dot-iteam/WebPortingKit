# Platform and build mode support

Use the same WebPortingKit product, import, application and route closures on macOS, Linux and Windows. The Embedded build helpers target Linux and Windows. Choose the build mode when compiling the consumer.

## Build the example

Use Swift 6.4. Linux and Windows require Zig 0.17.0 or newer on `PATH`. SwiftPM compiles the bindings automatically. Install OpenSSL 3 development libraries for standard Linux builds. Use a Visual Studio developer shell on Windows.

For Embedded Linux, use a host toolchain with the Embedded concurrency archives. For Embedded Windows, first install the matching win-embedded-swift concurrency profile. From the `MyServer` directory in <doc:GettingStarted>, run `swift package wpk-build --prepare-embedded --swift-source C:\src\swift` once with the corresponding Swift release sources. The per-user Unicode library is shared by projects using the same compiler, SDK, target and preparation script.

Use the same application for each build.

| Build | Command |
| --- | --- |
| Standard macOS, Linux or Windows | `swift run MyServer` |
| Embedded Linux | `swift package --scratch-path .build/embedded wpk-build --embedded --product MyServer --configuration release` |
| Embedded Windows | `swift package wpk-build --embedded --product MyServer` |

If standard Swift on Windows cannot find MSVC headers, run `swift package wpk-build --product MyServer` to forward the developer shell’s selected tools to SwiftPM. For either Windows plugin build, launch the executable at the printed `WPK_BUILD_ARTIFACT` path.

## Application API

The first example in <doc:GettingStarted> runs in every supported configuration. The repository’s `Tools/ApplicationSmoke` package exercises these calls over loopback without conditional compilation.

| Area | Available in both modes | Additional standard Swift features |
| --- | --- | --- |
| Server | `HTTPServer(app:)`, `.http`, `start(host:port:)`, `stop()` | HTTPS, HTTP/2, ALPN, paired listeners and transport policy |
| Routing | Exact and prefix methods, response and byte-array endpoints, HTTPBody and byte-array route closures, middleware, type-keyed and named request context, custom 404 | Connection upgrades, key-path context and Data-returning overloads |
| Requests | Request targets, paths, queries, headers, cookies, bounded buffered bodies, custom body decoding, raw form fields and multipart parts | Foundation URL components, body streams, Decodable forms and multipart models |
| Responses | Byte-array and HTTPBody builders, headers, string redirects, cookies, MIME types, ETags, Unix-second validators and HTTP/1.1 response trailers | Data, URL and Date conveniences and streamed bodies |
| JSON | Strings, Int, Bool, arrays and string-keyed dictionaries of these values | Arbitrary Encodable models and JSONDecoder |
| Resources | In-memory resources from byte arrays or body closures, including generated ETags | Static files, bundle resources and automatic Last-Modified dates for in-memory resources |
| Errors | Configurable fallback message | Dynamic disclosure rules and localized descriptions |

## Runtime differences

Embedded Swift buffers a request before calling middleware and closes the connection after one HTTP/1 response. Use `collectBytes(upTo:)` or `collectBody(upTo:)` in either mode. The standard server can deliver a stream, so reading the optional `body` property alone can miss network data. JSON object order and escape spelling can differ.

Both servers validate the header, body and connection budgets in `HTTPServerLimits`. Each listener admits 256 TCP connections by default. Lower `maximumConnections` for a memory-constrained process. The limit includes handlers that have been cancelled but have yet to return. Excess connections close before routing. Neither backend accepts Expect requests.

The Embedded server checks monotonic deadlines at phase changes and approximately every 100 ms while clients are active. The idle budget covers the request head. The request budget covers the body. The response budget covers application dispatch and writing the response. Partial reads do not extend these deadlines. Shutdown closes incomplete requests and gives active responses up to `shutdownGracePeriodSeconds` to finish.

These are cooperative deadlines. Keep blocking work off the executor, check for cancellation during long operations, and measure latency under realistic load. A handler that blocks the executor can delay timers and all other traffic. Standard Swift also supports persistent HTTP/1.1 connections, streaming queues and upgraded connection idle timeouts.

Embedded error responses always use the fallback message. Swift 6.4 Embedded lacks the dynamic protocol casts needed to recognize sensitive errors reliably. The standard-only features above include both runtime restrictions and backend capabilities that have yet to be implemented in Embedded mode.
