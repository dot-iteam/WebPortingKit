# Framework-Owned HTTP Types

Migrate applications to WebPortingKit's owned HTTP values and native OS transports.

See <doc:PlatformSupport> for availability of the replacement APIs in Embedded Swift.

> Important: This migration removes external package dependencies and the NIO backend. See <doc:StreamingAndLifecycle> for bounded streaming APIs.

## Scope of this migration

The public API uses WebPortingKit-owned ``HTTPMethod``, ``HTTPVersion``, ``HTTPHeaders``,
``HTTPResponseStatus``, ``HTTPRequestHead``, and ``HTTPBody``. These are concrete values,
not aliases or wrappers storing NIO values. Applications can import only WebPortingKit
(and Foundation when using its types). No NIO package or runtime dependency remains. HTTP codecs and HPACK are owned by WPK; TLS uses platform APIs or system OpenSSL.

This is an intentionally breaking API migration. No NIO compatibility module is included.

## API replacements

| Previous API | Current API / migration |
| --- | --- |
| `NIOHTTP1.HTTPMethod` | `WebPortingKit.HTTPMethod`; use `init(rawValue:)` for extension methods. Common methods retain `.GET`, `.POST`, etc. |
| `NIOHTTP1.HTTPHeaders` | `WebPortingKit.HTTPHeaders`; ordered fields with duplicates and ASCII case-insensitive lookup. |
| `NIOHTTP1.HTTPResponseStatus` | `WebPortingKit.HTTPResponseStatus`; standard constants or `init(statusCode:reasonPhrase:)`. Equality compares codes. |
| `NIOHTTP1.HTTPVersion` | `WebPortingKit.HTTPVersion`. |
| `NIOHTTP1.HTTPRequestHead` in `HTTPBodyLimitProviding` | `WebPortingKit.HTTPRequestHead`; the protocol's signature now uses the owned type. |
| `ByteBuffer` in request/response bodies | `HTTPBody(data:)`, `HTTPBody(string:)`, or `HTTPBody(bytes:)`. Use `.data` to decode with Foundation. |
| Mutable buffer reader/writer indices | Bodies represent complete bytes. `readerIndex` is always zero; use `append` or replace the body value. The full NIO buffer API is not reproduced. |
| Header extensions supplied by WebPortingKit on NIO headers | The helpers now extend WebPortingKit's headers only. |
| `HTTPServer.HTTPHandler` | Removed from public API; channel handling is an internal backend implementation. |
| `HTTPServer.HTTPHandler.ChannelCapture` | Removed. Async application dispatch captures owned values rather than a channel context. |
| `HTTPServer.HTTPHandler.RequestCombination` | Removed from public API; use bounded `request.collectBody(upTo:)`. |

The replacement types retain familiar names but have different type identities. Explicit
NIO values are not implicitly convertible. If an application separately uses NIO, qualify
names such as `WebPortingKit.HTTPHeaders` to avoid ambiguity. The owned types expose a
focused API rather than every NIO convenience method. NIO channel and buffer types are not reintroduced. The cache type name `HTTPCacheValidation` remains a direct alias of `HTTPCacheValidators`;
function labels and server configuration use the current APIs.

``HTTPRequest`` and ``HTTPContext`` now have public initializers for testing and custom
application dispatch. High-level routing, middleware, response helpers and server
`start`/`stop` retain their calling patterns.

```swift
import Foundation
import WebPortingKit

var app = HTTPApplication()
app.post { request in
    HTTPResponse(
        status: .created,
        headers: ["Content-Type": "application/octet-stream"],
        body: try await request.collectBody(upTo: 1_048_576)
    )
}
let response = HTTPResponse(body: HTTPBody(string: "Hello"))
let bytes: Data? = response.body?.data
```

## Internal transport boundary

`HTTPServer` delegates to `NativeHTTPServerBackend`. `HTTPExchange` applies routing, body limits, error filtering and response preparation to owned request values. HTTP/1 codecs, HTTP/2 frames and HPACK operate over native byte connections. Platform networking and TLS types stay internal.

The `HTTPServerBackend` enum and `backend:` initializer parameter are removed. Use `HTTPServer(identity:app:limits:)`; the platform selects its transport automatically. `HTTPSProtocolMode` still controls HTTP protocol negotiation.

## Memory and behavior

Headers preserve ordered duplicate fields. Bodies use Data value semantics; mutation and conversion may allocate. Network bodies use bounded single-consumer streams. No allocation-free or zero-copy guarantee is made. Invalid final statuses and header injection are rejected before encoding.

See <doc:NativeHTTPTransport> for persistence, shutdown, resource bounds and unsupported protocol transitions. Tests exercise the public API, raw HTTP bytes, real sockets, TLS negotiation and streaming on supported host platforms.
