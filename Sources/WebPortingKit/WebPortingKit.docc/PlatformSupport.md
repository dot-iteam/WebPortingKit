# Platform and build mode support

Use the same WebPortingKit product, import, application and route closures on macOS, Linux and Windows. The Embedded build helpers target Linux and Windows. Choose the build mode when compiling the consumer.

## Application API

The first example in <doc:GettingStarted> runs in every supported configuration. The repository’s `Tools/ApplicationSmoke` package exercises these calls over loopback without conditional compilation.

| Area | Available in both modes | Additional standard Swift features |
| --- | --- | --- |
| Server | `HTTPServer(app:)`, `.http`, `start(host:port:)`, `stop()` | HTTPS, HTTP/2, ALPN, paired listeners and transport policy |
| Routing | Exact and prefix methods, response endpoints, middleware, type-keyed request context, custom 404 | Connection upgrades, key-path context and Data-returning overloads |
| Requests | Method, paths, headers, cookies, `collectBody(upTo:)`, `receivedTrailers()`, `parseFormURLValues(_:)` | Foundation URL components, body streams, Decodable forms and multipart models |
| Responses | HTTPBody, status, headers, string redirects, cookies, MIME types, Cache-Control and explicit ETags and HTTP/1.1 response trailers | Data, URL and Date conveniences, generated validators and streamed bodies |
| JSON | Strings, Int, Bool, arrays and string-keyed dictionaries of these values | Arbitrary Encodable models and JSONDecoder |
| Resources | Return bytes with `HTTPResponse(body:)` | Static files, bundles and the Data-backed embedded resource helpers |
| Errors | Configurable fallback message | Dynamic disclosure rules and localized descriptions |

## Runtime differences

Embedded Swift buffers a request before calling middleware and closes the connection after one HTTP/1 response. Use `collectBody(upTo:)` in either mode. The standard server can deliver a stream, so reading the optional `body` property alone can miss network data. JSON object order and escape spelling can differ.

Both servers validate the header, body and connection budgets in `HTTPServerLimits`. Each listener admits 256 TCP connections by default. Lower `maximumConnections` for a memory-constrained process. The limit includes handlers that have been cancelled but have yet to return. Excess connections close before routing. Neither backend accepts Expect requests.

The Embedded server checks monotonic deadlines at phase changes and approximately every 100 ms while clients are active. The idle budget covers the request head. The request budget covers the body. The response budget covers application dispatch and writing the response. Partial reads do not extend these deadlines. Shutdown closes incomplete requests and gives active responses up to `shutdownGracePeriodSeconds` to finish.

These are cooperative deadlines. Keep blocking work off the executor, check for cancellation during long operations, and measure latency under realistic load. A handler that blocks the executor can delay timers and all other traffic. Standard Swift also supports persistent HTTP/1.1 connections, streaming queues and upgraded connection idle timeouts.

Embedded error responses always use the fallback message. Swift 6.4 Embedded lacks the dynamic protocol casts needed to recognize sensitive errors reliably. The standard-only features above include both runtime restrictions and backend capabilities that have yet to be implemented in Embedded mode.
