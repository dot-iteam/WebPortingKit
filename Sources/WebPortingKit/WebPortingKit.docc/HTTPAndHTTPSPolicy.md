# Central HTTP and HTTPS Policy

Serve the same application through HTTP and HTTPS, with a global redirect policy and per-endpoint overrides. The server enforces policy before application middleware and handlers; endpoints do not implement redirects themselves.

Paired listeners and transport policy require standard Swift. Use the single HTTP listener in <doc:GettingStarted> for either build mode.

```swift
var app = HTTPApplication()
app.get("health") { _ in HTTPResponse(status: .ok) }
app.post("auth", "login") { request in
    // Authentication runs only after the server accepts the transport.
    HTTPResponse(status: .ok)
}

var policy = HTTPTransportPolicy() // Global HTTP → HTTPS redirect.
try policy.endpoint("/auth", includingSubpaths: true, policy: .httpsOnly)
try policy.endpoint("/health", policy: .allowHTTP)
try policy.endpoint("/public-status", policy: .allowHTTPWhenHTTPSUnavailable)

let configuration = HTTPServerConfiguration(
    publicHost: "api.example.com",
    httpPort: 8080,
    httpsPort: 8443,
    tlsIdentity: .pair(
        privateKey: .file("/etc/ssl/private/server-key.pem"),
        certificate: .file("/etc/ssl/certs/server-chain.pem")
    ),
    httpsMode: .negotiated1to2,
    transportPolicy: policy
)
let server = HTTPServer(configuration: configuration, app: app)
try await server.start(host: "0.0.0.0")
```

`publicHost` is a trusted DNS name, IPv4 address, or bracketed IPv6 address without a port. It supplies the redirect authority; request Host, Forwarded and X-Forwarded-* headers never select the destination or establish TLS trust. The actual HTTPS listener port is appended unless it is 443. Redirects preserve the raw path, percent escapes, and query, use **307 Temporary Redirect** to preserve the method, and send `Cache-Control: no-store`. Unread HTTP bodies are not executed or forwarded; that connection is closed after the redirect. A client must resend the request over HTTPS.

## Global policy and overrides

| Policy | HTTP with available HTTPS | HTTP without available HTTPS | Valid HTTPS |
| --- | --- | --- | --- |
| `.redirectToHTTPS` (default) | 307 redirect | 503; handler does not run | Execute |
| `.httpsOnly` | 403; no redirect or handler | 403; no handler | Execute |
| `.allowHTTP` | Execute | Execute | Execute |
| `.allowHTTPWhenHTTPSUnavailable` | 307 redirect | Execute | Execute |

Set `HTTPTransportPolicy(defaultPolicy:)` to change the global policy. `endpoint(_:method:includingSubpaths:policy:)` overrides it centrally. An omitted method matches all methods. Selectors use normalized, case-insensitive path components, matching the default router's path semantics. The longest matching path wins, followed by exact over prefix and method-specific over any method. Repeating an identical selector replaces it. `/auth` with subpaths covers `/auth/login` but not `/authentication`. Query strings do not affect selection. Custom routers must keep policy selectors aligned with their own route semantics.

An HTTP request to a secure-only route is rejected even when a valid HTTPS listener is available. Use `.redirectToHTTPS` for a route whose plaintext request should redirect rather than be rejected. Policies also gate live endpoints before any HTTP/1.1 upgrade or HTTP/2 extended CONNECT handoff.

## Listener lifecycle and ports

Ports default to HTTP **80** and HTTPS **443**. Set `httpPort: nil` to omit HTTP, or `tlsIdentity: nil` to omit HTTPS. At least one listener is required. Port 0 requests an ephemeral OS-assigned port, primarily for tests. Nonzero HTTP and HTTPS ports must differ, because both use TCP. HTTPS supports `.http1`, `.http2`, and `.negotiated1to2`.

The configured server starts with `start(host:)`; do not pass a separate port. Both listeners share one application configuration. Stopping or cancelling the logical server shuts down both listeners. A bind/TLS configuration failure rolls back the other listener instead of leaving a partially running server. The existing single-listener `HTTPServer(identity:app:limits:)` API retains its behavior and uses `start(host:port:)`.

## Certificate expiry

Each server start snapshots the key and certificate files into memory. Certificate availability is based on the intersection of the loaded chain's validity dates and whether the HTTPS listener has bound. Checks include not-yet-valid and expired certificates, with unknown or malformed certificate data causing startup failure. This date check does not replace client certificate trust, hostname, revocation, or chain verification.

The server checks availability before routing and again after a handler returns. Configured TLS connections also have an expiry watcher: it closes the transport and cancels the connection work when the loaded certificate becomes invalid, including active responses and live sessions. The watcher checks at least once per second; it does not guarantee an exact real-time deadline or roll back work already committed by a handler. Application code must cooperate with cancellation.

When HTTPS is unavailable, only explicitly HTTP-permitted routes execute on the HTTP listener. Strict routes stay blocked. An HTTPS request is **never** replayed over HTTP or redirected to HTTP. A failed TLS handshake happens before the server can normally read the endpoint path; the client must make a separate HTTP request for an endpoint that permits it. HSTS and client policy may prohibit that request.

A certificate expiring on an established TLS connection does not itself remove encryption. This framework explicitly closes configured TLS sessions at expiry to enforce its server policy. Updating certificate files does not change an active server's identity or dates: stop and restart to load the replacement. HTTPS-only routes need successful renewal, not an insecure fallback. Mark only non-sensitive routes as HTTP-permitted; these policies do not scrub credentials or sensitive application data.
