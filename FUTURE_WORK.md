# HTTP/HTTPS policy — implemented 2026-11-18

The requested global redirect with centrally configured endpoint overrides is implemented. See [HTTP and HTTPS policy](Sources/WebPortingKit/WebPortingKit.docc/HTTPAndHTTPSPolicy.md).

- One logical server/application owns HTTP and HTTPS listeners, with configurable ports (defaults 80/443).
- The global default redirects HTTP to HTTPS with 307. Endpoint overrides can reject HTTP strictly, permit HTTP, or permit it only while HTTPS is unavailable.
- Loaded certificate dates are checked during operation. Expired TLS sessions are closed and cancelled; only opted-in endpoints may process separate plaintext requests.
- HTTPS requests are never transparently downgraded or replayed. Strict routes remain protected when no TLS identity is provided or certificates expire.
- The current ALPN mode is `.negotiated1to2`. HTTP/3 and its separate QUIC listener remain future work.

Certificate hot reload is not implemented; restart the server after renewal. Refer to the linked documentation for cancellation and TLS-handshake limits.
