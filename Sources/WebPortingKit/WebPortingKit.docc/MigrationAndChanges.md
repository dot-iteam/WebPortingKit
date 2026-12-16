# Migration and Recent Changes

Adopt the current workspace APIs and understand the behavior changes from hardening and partitioning.

This article records historical changes. See <doc:PlatformSupport> for current platform and build mode support.

## Scope

> Important: The subsequent transport migration intentionally replaces NIO types and removes public channel-handler types. See <doc:TransportMigration> for the current breaking changes.

> Important: Network request bodies and file responses now stream. Form decoding requires an explicit collection limit, and server limits provide the body-budget configuration API. See <doc:StreamingAndLifecycle> for the latest migration table and ownership rules.

These historical hardening notes compare the current workspace with its last committed source. They are not a versioned release announcement. The cache API renames below were already present before the hardening work; the subsequent partitioning moved declarations without removing their public names or changing their signatures.

## Cache API names

`HTTPCacheValidation` remains a direct type alias of `HTTPCacheValidators`, with no wrapper or runtime conversion. Use the current function labels below; redundant forwarding overloads are not provided.

| Previous spelling | Current API |
| --- | --- |
| `HTTPCacheValidation` | ``HTTPCacheValidators`` |
| `HTTPHeaders.add(cacheValidation:cacheControl:)` | `HTTPHeaders.add(cacheValidators:cacheControl:)` |
| `httpCacheHeaders(validation:cacheControl:)` | ``httpCacheHeaders(validators:cacheControl:)`` |
| `isNotModified(request:validation:)` | ``isNotModified(request:validators:)`` |

Previous call sites (update function labels):

```swift
let validation = HTTPCacheValidation(eTag: HTTPETag("\"v1\""))
headers.add(cacheValidation: validation)
let cacheHeaders = httpCacheHeaders(validation: validation)
let fresh = isNotModified(request: request, validation: validation)
```

After:

```swift
let validators = HTTPCacheValidators(eTag: HTTPETag("\"v1\""))
headers.add(cacheValidators: validators)
let cacheHeaders = httpCacheHeaders(validators: validators)
let fresh = isNotModified(request: request, validators: validators)
```

## Deprecated APIs

No public API currently has a compiler deprecation annotation. The new `from(...)` factories do not deprecate their corresponding initializers. String-based MIME helpers remain supported alongside ``HTTPMimeType`` overloads.

## Added APIs

- ``HTTPApplication/errorFilter``, ``HTTPErrorFilter``, ``HTTPPublicError``, and ``HTTPSensitiveError`` configure client-visible error responses. See <doc:ErrorFiltering>.
- ``MultipartFormStream/isMalformed`` distinguishes a malformed stream from normal termination when manually consuming parts.
- ``HTTPMimeType`` and MIME-typed response helper overloads supplement existing string-based helpers.
- ``HTTPCacheValidators/from(lastModified:eTag:)``, ``HTTPETag/from(value:)``, and ``HTTPLastModified/from(date:)`` provide factory alternatives.

## Behavior Changes

| Area | Current behavior and migration impact |
| --- | --- |
| Errors | Debug builds expose unblocked details by default. Release builds expose public errors or errors allowed explicitly by the filter. Block rules and sensitive markers win. Hidden errors return a nonempty plain-text 500 message. |
| TLS | Invalid TLS setup throws before binding. One TLS context is loaded per server start; restart after replacing certificate files. |
| Multipart | Malformed headers, duplicate parameters, invalid boundaries, and incomplete forms are rejected. A malformed suffix invalidates the decoded form; closing-boundary epilogues are ignored. |
| URL-encoded forms | Invalid UTF-8 is rejected instead of replacing malformed bytes. |
| Response framing | HEAD suppresses the body while retaining representation length. 204/304 suppress bodies; 205 suppresses content and uses zero length. HTTP/1 responses with trailers use chunked framing. |
| Invalid response headers | Invalid names, control characters, or reason phrases become an empty 500 response. This output-validation fallback is separate from thrown-error filtering. |
| Body limits | Application limits also apply to unmatched requests, including direct router calls. Rejection clears stale response bodies and trailers. Negative effective limits clamp to zero. |
| Data-returning routes | Middleware response headers are preserved instead of being discarded. |
| Caching | 304 helpers apply only to GET/HEAD. If-None-Match takes precedence; repeated fields and quoted commas are handled. A standalone wildcard matches an existing representation even without an ETag. |
| Cookies | Non-finite or unrepresentable Max-Age values are ignored instead of trapping. |
| Static files | Only regular files are served; pipes, devices, directories, and escaped paths are rejected. |

The example executable now defaults to `127.0.0.1:8080`. Set `PORT` to change its port. Set both `TLS_KEY_PATH` and `TLS_CERT_PATH` to enable negotiated HTTPS. Startup errors propagate instead of being ignored. These settings belong to the example, not the framework API.

## Partitioning and Testing

Routing, handler adapters, server configuration, channel processing, request accumulation, MIME parsing, decoder containers, and static-file checks now live in focused implementation files within the same module. That partitioning preserved nested public names at the time. The subsequent <doc:TransportMigration> removes public channel-handler types and replaces NIO-valued public signatures.

The partitioning validation passed 216 tests in both debug and release on macOS. Framework-only debug coverage measured 95.32% of lines and 97.59% of functions; each of the six decoder container files reached 100% function coverage. Coverage measures execution, not proof that every input or platform is correct. The repository's `PARTITIONING_REVIEW.md` records remaining gaps and the existing EmbeddedChannel thread-affinity warnings.

Concurrent lifecycle operations, descriptor-safe filesystem access against local symlink replacement races, streaming resource limits, and Linux validation remain separate work. See `HARDENING_REVIEW.md` in the repository for the scope of the review.

## Explicit HTTP/1.1 and HTTP/2 negotiation mode

`HTTPSProtocolMode.negotiated` is renamed to `HTTPSProtocolMode.negotiated1to2`. Update the `mode:` argument at existing call sites. This is a source-breaking rename without a compatibility alias. Behavior remains TCP/TLS ALPN negotiation between HTTP/2 and HTTP/1.1; HTTP/3 is not included.

The intermediate spelling `.negotiatedHTTP1AndHTTP2` is also replaced by `.negotiated1to2`. Use `HTTPServer(configuration:app:)` and `start(host:)` for the new paired-listener policy API; the single-listener initializer and `start(host:port:)` remain supported. See <doc:HTTPAndHTTPSPolicy>.
