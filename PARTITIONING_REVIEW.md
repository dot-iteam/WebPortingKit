# Partitioning and deeper tests

## Structure and compatibility

Public type names, nesting, initializer signatures, and route-registration overloads remain in the WebPortingKit module. The partitioning introduces internal implementation boundaries, not new packages or products. No package manifest or dependency constraint was changed.

| Area | Components |
| --- | --- |
| Routing | HTTPApplication, DefaultHTTPRoutingHandler, RouteHandlers |
| Server | HTTPServer, HTTPServerConfiguration, HTTPChannelHandler, HTTPRequestAccumulator |
| Multipart | MultipartForm, MultipartFormStream, MIMEParameters |
| Form decoding | Decoder drivers, keyed/unkeyed/single-value containers, FormDataScalar |
| Static files | StaticFiles, StaticFileProbe, StaticFilePath |

The existing nested names HTTPServer.HTTPHandler and HTTPServer.HTTPHandler.RequestCombination are retained through extensions. Helpers needed across files use internal access and are tested with @testable import; they are not exposed as public API.

## Bugs reproduced and fixed

1. Data-returning route adapters replaced the entire response, erasing middleware headers. They now update status/body and add response headers while preserving existing middleware metadata.
2. Calling the default router directly on an unmatched path bypassed the application body limit. Matched and unmatched paths now share the same body-limit and middleware flow; rejected requests also clear stale body/trailer values.
3. A 205 Reset Content response could send content. Response preparation now clears its body/trailers and sends Content-Length: 0.
4. Request accumulation now has directly testable begin/append operations. Starting a request resets previous state; arithmetic checks also reject inconsistent externally mutable accumulator counters without overflowing.

Behavior changes above are bug fixes; applications relying on discarded middleware headers, oversized unmatched requests, or 205 bodies will observe a difference.

## Validation

- 216 tests in 24 suites pass in both macOS debug and release SwiftPM runs.
- All six form decoder container files have 100% measured function coverage.
- Framework-only coverage: **95.32% lines (2585/2712)**, **97.59% functions (486/498)**, **91.57% regions (1140/1245)**.
- Parameterized tests exercise all 32 GET/POST/PUT/DELETE exact/prefix registration variants and every supported scalar overload across the six containers.
- Multipart tests include binary payload preservation and every byte-truncation point of a valid sample.
- Filesystem tests cover regular files, directories, missing paths, prefix collisions, and symlink escapes.
- Existing real HTTP/HTTPS, HTTP/2, middleware, and lifecycle tests remain passing.
- The active Xcode scheme during inspection was SwiftHT. The framework-specific results above are from direct SwiftPM validation, not that unrelated scheme's build.

Coverage is execution coverage, not proof of correctness. It is not 100%: the remaining measured entries include generated fallback/precondition closures, two router registration overloads, and the HTTP/1 ALPN-negotiation closure. Some platform-specific paths are excluded from this macOS binary. No Linux build or exhaustive fuzzing claim is made.

Existing EmbeddedChannel async tests still emit NIO thread-affinity warnings. New component tests avoid that harness except for the existing integration suite. Lifecycle concurrency, descriptor-safe filesystem access, and resource-limit concerns from HARDENING_REVIEW.md remain separate work.

## Reproduce

```sh
swift test --enable-code-coverage
swift test -c release
```

Run from the WebPortingKit package directory. In this sandbox, writable temporary module/package caches and --disable-sandbox were needed for SwiftPM. Coverage was exported with llvm-cov from the SwiftPM-generated test binary and default.profdata.

## Per-file debug coverage

| File | Lines | Functions |
| --- | ---: | ---: |
| BundleResources.swift | 89.23% | 100% |
| CacheControl.swift | 95.24% | 100% |
| Context.swift | 100% | 100% |
| Cookie.swift | 95.15% | 100% |
| DefaultHTTPRoutingHandler.swift | 94.19% | 90.91% |
| ETag.swift | 98.89% | 95.24% |
| EmbeddedStaticFiles.swift | 98.78% | 100% |
| FormDataDecoder.swift | 81.63% | 100% |
| FormDataKeyedDecodingContainer.swift | 95% | 100% |
| FormDataScalar.swift | 100% | 100% |
| FormDataSingleValueDecodingContainer.swift | 98.33% | 100% |
| FormDataUnkeyedDecodingContainer.swift | 100% | 100% |
| FormURL.swift | 98.44% | 100% |
| HTTPApplication.swift | 100% | 100% |
| HTTPChannelHandler.swift | 94.85% | 87.5% |
| HTTPErrorFilter.swift | 100% | 100% |
| HTTPRequestAccumulator.swift | 100% | 100% |
| HTTPServer.swift | 92.03% | 95.65% |
| HTTPServerConfiguration.swift | 100% | 100% |
| LastModified.swift | 98.15% | 92.31% |
| MIMEParameters.swift | 100% | 100% |
| MimeTypes.swift | 100% | 100% |
| MultipartForm.swift | 95% | 100% |
| MultipartFormDecoder.swift | 93.06% | 100% |
| MultipartFormKeyedDecodingContainer.swift | 90.55% | 100% |
| MultipartFormSingleValueDecodingContainer.swift | 96.67% | 100% |
| MultipartFormStream.swift | 98.02% | 89.47% |
| MultipartFormUnkeyedDecodingContainer.swift | 88.1% | 100% |
| RequestBody.swift | 80% | 100% |
| ResponsePreparation.swift | 100% | 100% |
| RouteHandlers.swift | 100% | 100% |
| Security.swift | 91.3% | 100% |
| StaticFilePath.swift | 96.92% | 90% |
| StaticFileProbe.swift | 92.86% | 100% |
| StaticFiles.swift | 95.77% | 100% |
| Types.swift | 98.26% | 93.75% |
