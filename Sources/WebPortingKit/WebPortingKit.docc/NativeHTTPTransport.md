# Native HTTP Transport

The default server uses WPK-owned HTTP codecs directly over OS networking. There are no external Swift package dependencies.

This article describes standard Swift. For the buffered HTTP/1 server in Embedded Swift, see <doc:PlatformSupport>.

```swift
let server = HTTPServer(app: app)
try await server.start(host: "127.0.0.1", port: 8080)
```

## Platform implementations

| Platform | Networking | TLS |
| --- | --- | --- |
| Apple | Network.framework | Security identities imported in memory; Network.framework TLS |
| Windows | Winsock and IOCP | Schannel |
| Linux glibc | Nonblocking POSIX sockets | System OpenSSL |
| Linux musl | Nonblocking POSIX sockets | OpenSSL archives built for the matching musl SDK |

TLS requires at least TLS 1.2. Secure identities support `.http1`, `.http2`, or `.negotiated1to2`. HTTP/2-only mode rejects clients that do not negotiate `h2`. No keychain writes are required to import a server identity.

## HTTP behavior

HTTP/1.1 connections persist when the request body was consumed and neither side requests closure. Pipelined responses preserve request order. Unread request bodies cause connection closure after the response. HTTP/1.0 connections close after each response. Absolute-form targets supply the effective Host authority and are normalized before routing.

HTTP/2 uses WPK-owned HPACK, multiplexed streams, bounded body queues, connection and stream flow control, trailers, deadlines, and GOAWAY during shutdown. Response encoding uses a stateless header encoder. The server accepts up to 16 concurrent streams per connection. Each listener admits up to `limits.maximumConnections` TCP connections, with a default of 256.

`HTTPServerLimits` controls header budgets, body sizes, queue sizes, response chunks, and deadlines. HTTP/1 reads one bounded fragment at a time. HTTP/2 queues are bounded by both byte and chunk limits; exhausted budgets can reset the stream. File operations run on a bounded Foundation operation queue.

## Lifecycle

`start` suspends until shutdown. Duplicate starts throw `alreadyRunning`. `stop` closes the listener, closes idle connections, drains active responses up to the grace period, then cancels outstanding work. Noncooperative application tasks cannot prolong transport shutdown indefinitely. A stopped server can restart.

## Protocol limits

Expect requests receive 417; ordinary CONNECT proxy requests receive 501. Explicit connection endpoints support HTTP/1.1 upgrades and HTTP/2 extended CONNECT; see <doc:ConnectionEndpoints>. General informational responses, tunnels, WebSocket framing, HTTP/2 server push and cleartext HTTP/2 upgrades are not implemented. HTTP/1 parsing deliberately rejects ambiguous framing; see <doc:HTTP1Codec>. The server is not a general-purpose transparent proxy.

## Linux linking

A normal SwiftPM build links the Swift runtime, glibc, and system OpenSSL dynamically. A fully static consumer uses the matching Swift Static Linux SDK and musl OpenSSL archives. The repository's `LINUX_LINKING.md` documents build commands and checks for absent ELF interpreter and dynamic-library requirements. Dynamic test success alone does not verify static linking.
