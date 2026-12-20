# Transport-Independent HTTP/1 Codec

An internal, incremental request decoder and final-response encoder serve the macOS, Linux and Windows transports.

## Current status

The default native server uses this codec for cleartext and TLS HTTP/1 connections. HTTP/2 uses its own frame codec and HPACK implementation. See <doc:NativeHTTPTransport>.

The same codec processes HTTP/1 in standard and Embedded Swift using WebPortingKit HTTP values. See <doc:PlatformSupport> for server behavior in each mode.

## Explicit types and ownership

| Type | Responsibility |
| --- | --- |
| `HTTP1RequestTarget` | Distinguishes origin, absolute, authority, and asterisk forms; preserves escaping. |
| `HTTP1RequestDecoder.Limits` | Bounds head bytes, field count, cumulative body size, emitted body chunks, and chunk-size lines. |
| `HTTP1RequestDecoder.Framing` | No body, Content-Length, or chunked transfer coding. |
| `HTTP1RequestDecoder.Event` | A request head, a body chunk, or the end with trailers. |
| `HTTP1RequestDecoder.Failure` | Typed protocol, budget, input, and lifecycle failures. |
| `HTTP1ResponseEncoder.BodyLength` | A known representation length or a streaming representation. |
| `HTTP1ResponseEncoder.Framing` | Suppressed, fixed-length, chunked, or close-delimited output. |
| `HTTP1ResponseEncoder.Head` | Encoded head bytes, selected framing, and required connection-close behavior. |
| `HTTP1ResponseEncoder.Failure` | Typed sequencing, field, size, and framing failures. |

Codec operations use Swift typed throws (`throws(Failure)`), so the failure type is part of each function signature.

Each codec is a mutable value owned by one connection executor. `Sendable` allows moving values between concurrency domains; it does not permit concurrent mutation of a shared instance.

The decoder accepts a `Data` fragment and an inout integer offset from that fragment's start index. It returns at most one event per call and leaves subsequent bytes with the caller. Continue calling with the updated offset until it returns nil. An end event can be returned without consuming bytes, so drain events before reporting EOF with `finish()`.

This contract lets the transport stop decoding when the consumer has no capacity. The decoder does not queue complete requests or accumulate body bytes. It retains bounded partial-line and header storage; returned body chunks own bounded Data storage. Foundation and Swift collections still allocate memory. These components do not promise zero allocations or a bound on total process memory.

Head budgets include the request line, separators, and CRLF bytes. Trailers get a separate head budget and field-count budget. Chunk-line limits include CRLF; body limits count decoded payload bytes. Numeric parsing checks overflow before multiplication. A decoder error is terminal: close the connection rather than attempting resynchronization.

The response encoder returns bytes synchronously. The transport must await each write before producing another body chunk. Fixed-length responses reject underflow and overflow; empty chunks do not terminate chunked messages. Only `encodeEnd()` emits the final chunk. HEAD and body-forbidden statuses suppress payloads.

## Deliberate strictness

The implementation follows the framing model in [RFC 9112](https://www.rfc-editor.org/rfc/rfc9112.html), with a conservative acceptance policy:

- Requires CRLF and rejects obsolete folded field lines and whitespace before a colon.
- Rejects Content-Length combined with Transfer-Encoding, duplicate lengths even when equal, and comma-separated lengths.
- Supports only a single `chunked` transfer coding on HTTP/1.1 requests.
- Requires one nonempty, syntactically valid Host authority on HTTP/1.1 requests. Ports must be in 1...65535; IPvFuture and scoped IPv6 literals are not supported yet.
- Accepts absolute targets only for HTTP and HTTPS, disallows user information, and requires percent-encoded non-ASCII target bytes. Authority targets require CONNECT; asterisk targets require OPTIONS.
- Rejects sensitive and framing-related request trailers, including fields named by Connection.
- Final-response encoding rejects informational responses and successful CONNECT tunnels. It closes HTTP/1.0 connections rather than negotiating persistence.
- Initial response-trailer support is restricted to Digest, Content-Digest, Repr-Digest, and Server-Timing.
- Field values preserve octets through a one-Unicode-scalar-per-byte representation. The encoder rejects values outside that representation instead of silently replacing them.

These policies apply to the default native backend.

## Validation and remaining work

Tests cover fragmentation at every split position, one-byte input, pipelining, malformed framing, overflow, budgets, EOF, failure terminality, request-target forms, response framing, and field injection. A one-byte delivery corpus checks decoded heads, bodies and trailers against explicit wire expectations.

Run `swift test` and `swift test -c release` on macOS. Use `Scripts/validate-linux.sh` for Linux and the Windows test helper for Windows. Build consumers using `swift build`. See <doc:PlatformSupport> for Windows toolchain selection. SwiftPM builds the native Zig bindings automatically. The integration suite covers native sockets, TLS, persistence and bounded shutdown. Linux static linking is verified separately with the Static Linux SDK. Fuzzing and exhaustive HTTP conformance testing remain additional validation work.
