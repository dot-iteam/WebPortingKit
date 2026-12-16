# HTTP and Live Connection Endpoints

Register closures on `HTTPApplication` for ordinary HTTP responses, live connections, or a choice between them. Omitting `method` on `endpoint` matches any routable HTTP method. An exact method registration takes precedence over an any-method registration at the same path. `connectionEndpoint` defaults to GET.

Ordinary response endpoints work in both modes. Live connections and protocol upgrades require the standard server.

```swift
import Foundation
import WebPortingKit

var app = HTTPApplication()
app.endpoint("/health", method: .GET) { _ in
    HTTPResponse(status: .ok, body: HTTPBody(string: "ready"))
}

let echo = HTTPConnectionUpgrade(protocolName: "echo") { stream in
    let size = min(stream.maximumReadChunkBytes, stream.maximumWriteChunkBytes)
    while let chunk = try await stream.read(maximumBytes: size) {
        try await stream.write(chunk)
    }
}
app.connectionEndpoint("/echo") { _ in echo }
app.endpoint("/optional", method: .GET) { request -> HTTPEndpointResult in
    if request.headers.contains(name: "upgrade") {
        return .connection(echo)
    }
    return .response(HTTPResponse(status: .ok, body: HTTPBody(string: "HTTP response")))
}
```

## Handshake and ownership

A connection endpoint receives the HTTP request first. Middleware runs before the endpoint and can reject it. For HTTP/1.1, consume any request body before returning an upgrade; an unread body prevents handoff. WPK validates an HTTP/1.1 request's `Connection: Upgrade` and matching `Upgrade` protocol, validates the response fields, and sends 101 before invoking the live handler. Protocol-specific negotiation and authentication belong in the endpoint's negotiation closure. Additional handshake fields can be supplied through `HTTPConnectionUpgrade.headers`; framing and upgrade headers are managed by WPK.

The stream preserves bytes already read after the HTTP request and continues through the existing transport, including TLS. It supports `read`, `write`, `close`, and asynchronous iteration. EOF returns `nil`; a read EOF still allows writes. One read and one write may overlap. Additional simultaneous readers or writers throw an error. Writes await transport completion rather than accumulating an unbounded application queue.

Returning or throwing from the live handler ends the session: the whole connection for HTTP/1.1, only the individual stream for HTTP/2. Cancellation, server shutdown, and the inactivity deadline also end it and resolve pending I/O. Keep connection work inside the handler's lifetime. An error after 101 closes the connection without appending an HTTP error response.

## Limits and supported protocols

`maximumReadChunkBytes` and `maximumWriteChunkBytes` expose per-operation bounds. The read bound is the smaller of `maximumQueuedBodyBytes` and 64 KiB; the write bound is `maximumResponseChunkBytes`. `HTTPServerLimits.connectionIdleTimeoutSeconds` defaults to 60 seconds and is refreshed by successful nonempty reads and writes. HTTP request and response body totals do not limit the lifetime byte count after the live handshake. The negotiated protocol should impose its own message and session limits.

This API supports HTTP/1.1 protocol upgrades and generic HTTP/2 extended CONNECT. It does not implement WebSocket handshake validation, framing, masking, or control frames. Ordinary CONNECT proxy tunnels remain unsupported and receive 501. HEAD cannot upgrade, and Expect requests retain their 417 response.

## HTTP/2 extended CONNECT

Register with `method: .CONNECT` for HTTP/2, or `method: nil` to share the route with HTTP/1.1 upgrades. The default remains GET for existing HTTP/1.1 users.

```swift
app.connectionEndpoint("/echo", method: nil) { request in
    // HTTP/2 exposes :protocol separately from ordinary headers.
    // The framework also verifies it matches the selected protocol.
    HTTPConnectionUpgrade(protocolName: "echo") { stream in
        for try await chunk in stream {
            try await stream.write(chunk)
        }
    }
}
```

The server advertises `SETTINGS_ENABLE_CONNECT_PROTOCOL = 1`. After receiving that setting, a client sends HEADERS containing `:method = CONNECT`, `:protocol = echo`, `:scheme = https`, `:authority`, and `:path = /echo`. Middleware and routing run normally. The accepted response has `:status = 200`, without END_STREAM, Connection, Upgrade, or Content-Length. A combined endpoint can reject negotiation with an ordinary non-2xx response. An ordinary 2xx response cannot accidentally open a tunnel; the framework replaces it with 500. Invalid protocol selections or handshake response fields reset only the requesting stream.

The handler reads DATA payloads and writes bytes which the framework splits into DATA frames. Stream and connection flow control apply; queued input and individual operations remain bounded. HTTP body total limits do not cap the live session. Any DATA received during negotiation stays in the bounded live queue, rather than being exposed as `request.bodyStream`. Extended CONNECT requests with Content-Length are rejected; sessions have no declared body length.

Peer END_STREAM produces read EOF while writes remain possible. A normally returning handler sends END_STREAM; unread peer input is then cancelled. Explicit close, failure, timeout, or cancellation resets that stream. Other streams continue on the shared connection. Server shutdown sends GOAWAY and cancels live sessions. Application protocols remain responsible for message boundaries, authentication, and session-specific limits.
