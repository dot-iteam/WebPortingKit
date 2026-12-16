# Workspace hardening review

This review applies focused fixes on top of the workspace's existing uncommitted changes. Third-party source and dependency constraints were not edited.

## Changes

- TLS configuration errors now throw instead of allowing a secure identity to produce a plaintext pipeline. The TLS context is prepared once before binding instead of loading keys and certificates for every accepted connection.
- Outbound response headers, trailers, and reason phrases are validated before encoding; invalid output becomes an empty 500 response. Route exception disclosure is now configurable through HTTPErrorFilter: debug details are enabled unless blocked, release details require public-error conformance or an explicit allow rule, and sensitive errors receive a nonempty fallback.
- Response preparation suppresses bodies and trailers for HEAD, 204, and 304 responses, preserves explicit HEAD representation lengths, and uses chunked HTTP/1 framing when trailers exist.
- Request body accumulation uses subtraction before addition to avoid overflow. Negative effective limits clamp to zero. Application body limits apply to unknown routes too.
- Multipart parsing checks complete delimiter lines, closing boundaries, bounded boundary syntax, duplicate parameters, quoted parameters, and part headers. A malformed suffix invalidates the whole decoded form. Epilogues cannot introduce extra fields.
- URL-encoded form decoding rejects invalid UTF-8 instead of replacing bytes.
- Cookie Max-Age rejects non-finite and unrepresentable values instead of trapping.
- Conditional 304 helpers apply only to GET/HEAD; If-None-Match takes precedence. ETag matching preserves quoted commas and combines repeated header fields.
- Static files reject non-regular filesystem entries, such as pipes and devices.
- Corrected the non-Apple bootstrap branch's optional event-loop-group usage. Linux compilation has not been validated here.
- The example defaults to 127.0.0.1:8080, accepts PORT and paired TLS_KEY_PATH/TLS_CERT_PATH values, uses ALPN negotiation for TLS, and propagates startup errors.
- Added HardeningTests and corrected existing multipart fixtures whose closing delimiter ended with a lone carriage return.

HTTP response and multipart behavior were checked against [RFC 9110](https://www.rfc-editor.org/rfc/rfc9110.html) and [RFC 2046](https://www.rfc-editor.org/rfc/rfc2046.html).

## Validation

- Swift package build and all 169 tests in 19 suites passed on macOS, including real HTTP/1.1, TLS HTTP/1.1, HTTP/2, negotiated TLS, and stop/restart tests.
- The example executable also built successfully through an isolated SwiftPM validation package using Xcode's existing dependency checkouts.
- Package resolution selected NIO 2.105.0, NIO HTTP/2 1.46.0, NIOSSL 2.37.6, and NIO Transport Services 1.28.0 for that run.
- The active Xcode MyExecutable scheme failed before compilation with a missing package product: webportingkit_WebPortingKit.WebPortingKit. That scheme exposes no tests. Validation therefore used SwiftPM with writable temporary caches.
- Existing asynchronous EmbeddedChannel tests emit NIO thread-affinity warnings. They should migrate to NIO's asynchronous testing channels; passing assertions do not resolve those warnings.

## Remaining concerns

This is a bounded source hardening pass, not a penetration test or a guarantee of security.

- Server lifecycle resources remain mutable under unchecked Sendable. Concurrent start/stop, stop during bind, cancellation, and single-owner shutdown need an actor-owned lifecycle design and dedicated stress tests.
- Static-file containment is checked before reopening the path. A local process able to mutate the served tree can race symlink replacement. Descriptor-relative open and metadata reads are needed to close this race. Serve trusted, read-only directories meanwhile.
- Static responses buffer whole files. Streaming, response size budgets, connection/request deadlines, and cancellation of disconnected requests require further work.
- Validate persistent-connection shutdown, malformed request targets, response framing, and pipelining with wire-level adversarial tests.
- Cached embedded-resource validators assume immutable data for a stable resource ID.
- No Linux build, load test, fuzz campaign, or dependency advisory audit was completed.
