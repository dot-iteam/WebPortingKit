# Implementation checkpoint

## Windows consumer builds — 2026-12-20

On Windows 11 ARM64 in Parallels, Swift 6.4.2 and 6.4.4 built the [README server](README.md#quick-start) with the default SwiftPM build system through `wpk-build`. The command plugin forwarded the developer shell's MSVC and SDK paths. Plain `swift build` on this machine failed to find `setjmp.h`. The test helper passed 423 Swift tests and 4 Zig tests on each release with the default build system. The Swift 6.4.4 release build of ApplicationSmoke also passed the loopback and deadline checks. The isolated 6.4.4 compiler rejected the 6.4.2 Embedded profile as expected.

After one Unicode preparation with Swift 6.4.2, a separate consumer built in Embedded mode without a Swift source path. Both modes passed JSON, 4,096-byte binary echo and 4,097-byte rejection checks. Cache tests covered concurrent publication, reuse, mismatched inputs and repair. The Embedded ApplicationSmoke executable also passed loopback checks on ARM64 and under x64 emulation. The x64 check used the PowerShell helper with a separate x64 concurrency profile and a cross-compiled Zig archive. It did not exercise a native x64 SwiftPM host.

## Consumer and transport checks — 2026-12-19

The [quick start](README.md#quick-start) uses a separate executable package with no application-side plugin declarations. The same manifest and source passed loopback GET, POST and oversized-body checks on macOS, Linux and Windows in standard Swift and on Linux and Windows in Embedded Swift. A local Git revision also resolved and built on Linux in both modes. The Windows Embedded command compiles the main target and framework together. See [Windows setup](WINDOWS.md#embedded-swift) for its limits.

| ARM64 check | Result |
| --- | --- |
| macOS debug | 425 Swift tests passed |
| Linux Docker debug and release | 429 Swift tests passed in each configuration |
| Windows 11 in Parallels | 423 Swift tests and 4 Zig tests passed |
| macOS Thread Sanitizer | 27 tests passed across streaming, cancellation, flow control and request targets |
| macOS stress | Five runs of 91 tests passed |
| Linux release consumers | glibc and static musl passed ELF inspection, HTTP, TLS, HTTP/2 and ALPN checks |
| Documentation | DocC conversion passed with warnings treated as errors |

These checks cover the listed configurations. Earlier coverage, sanitizer and protocol reports below describe their own revisions.

## Full-project QA — 2026-11-18

The November validation is recorded in [the final QA report](Reports/final-qa-2026-11-18.md). macOS debug/release and full ThreadSanitizer pass 396 tests; Linux ARM64 and emulated x86_64 debug/release pass 398 tests. Twenty stress runs, 10.6 million fuzz inputs, 147 strict h2spec cases, both ARM64 linking modes, and the example build passed. Named-declaration coverage is 636/636 on macOS and 649/649 on Linux. Raw LeakSanitizer still reports the existing Swift/FoundationNetworking signatures; the unchanged explicit baseline and independent leak controls pass. This qualification and remaining validation limits are detailed in the report.

QA added public configuration boundary tests, separate HTTP/1.1 and HTTP/2 active-expiry cases, and central-policy/lifecycle coverage to the stress runner. No new runtime defect was reproduced and no production code change was necessary.

## Central server policy implementation — 2026-11-18

The current mode name is `.negotiated1to2`. `HTTPServer(configuration:app:)` now owns paired HTTP/HTTPS listeners for one application, with global 307 redirection and central per-endpoint overrides (`httpsOnly`, `allowHTTP`, `allowHTTPWhenHTTPSUnavailable`). Ports default to 80/443; a trusted public host determines redirect destinations. Use `start(host:)` with this configuration.

Loaded certificate-chain dates gate requests before middleware and after handlers. Active configured TLS connections are cancelled on expiry; secure-only routes never execute over HTTP. No HTTPS replay/downgrade or certificate hot reload is performed. Both listeners stop together and partial startup rolls back. See [HTTP and HTTPS policy](Sources/WebPortingKit/WebPortingKit.docc/HTTPAndHTTPSPolicy.md) for precise semantics and limits. FUTURE_WORK.md now records this work as implemented.

Validation: Xcode build-for-testing passed; macOS debug passed 389 implementation + 6 public API tests; Linux ARM64 debug passed 391 implementation + 6 public API tests. Targeted macOS Thread Sanitizer passed 35 tests covering central policy and live HTTP/1.1/HTTP/2 endpoints. Tests include real paired listeners and TLS, custom-port redirects, Host spoofing, certificate-date boundaries, expiry during an active TLS handler, missing TLS, strict live-endpoint rejection, shutdown/restart, cancellation, and partial-bind rollback.

The sections below describe earlier checkpoints and naming.

## Negotiation naming and deferred endpoint transport policy — 2026-11-18

Renamed `.negotiated` to `.negotiatedHTTP1AndHTTP2` throughout framework code, the example, Linux smoke tool, tests, and current documentation. This source-breaking rename preserves existing HTTP/1.1–HTTP/2 ALPN behavior and distinguishes it from future HTTP/3 availability policy. Xcode build-for-testing passed; macOS passed 376 implementation + 6 public API tests; Linux ARM64 passed 378 implementation + 6 public API tests, including the HTTP/1.1 and HTTP/2 live endpoint suites.

Before future server transport-policy work, revisit [FUTURE_WORK.md](FUTURE_WORK.md): centrally configured per-endpoint HTTP-to-HTTPS redirection, separate configurable ports, explicit HTTP eligibility during certificate expiry, and strictly HTTPS-only endpoints. This is recorded future work, not implemented behavior or a scheduled notification.

## Live endpoints update — 2026-11-18

Generic HTTP/2 extended CONNECT now advertises setting 0x8, validates `:protocol`, routes CONNECT through middleware, and accepts live sessions with HTTP 200. `HTTPConnectionStream` adapts an individual HTTP/2 stream with bounded queues, stream/connection flow control, read EOF, cancellation, idle expiry, and shutdown. Other streams retain the shared connection. Register `method: .CONNECT` for HTTP/2 or `method: nil` for both versions; the default remains GET. WebSocket framing and ordinary CONNECT proxy tunnels remain outside scope.

The HTTP/1.1 path was reviewed and its existing handshake, buffered handoff, concurrency, failure, and shutdown tests rerun. The shared live-stream idle timer now ignores stale timer generations and empty EOF reads. HTTP/2 resets now send their control frame even when cancelling their own handler, and before closing a drained socket.

Validation for this update: Xcode build-for-testing passed; macOS debug passed 376 implementation and 6 public API tests; Linux ARM64 debug passed 378 implementation and 6 public API tests; targeted macOS Thread Sanitizer passed 23 tests. New wire tests cover negotiation, rejection, middleware, concurrent ordinary/live streams, independent live-stream closure, flow control, peer resets, EOF, timeout, and shutdown. No WebSocket behavior was added.

The earlier checkpoint below is historical; its HTTP/1 Upgrade and extended CONNECT limitations are superseded by this update and <Sources/WebPortingKit/WebPortingKit.docc/ConnectionEndpoints.md>.

## Earlier checkpoint — 2026-11-17

## Requirements carried forward

- WPK owns its HTTP implementation and uses OS networking and TLS directly.
- OpenSSL is an allowed OS dependency on Linux.
- Consumers support dynamic Swift runtime + glibc and static Swift runtime + musl.
- Source and tests are partitioned by functionality; see SOURCE_MAP.md.
- Foundation and Dispatch remain toolchain libraries, as stated during implementation.

## Completed

All external Swift package dependencies and the NIO backend have been removed. `Package.swift` has an empty package dependency list. `CWPKOpenSSL` and `CWPKWindows` expose the native bridges through internal module maps. SwiftPM runs a build-tool plugin to compile their Zig implementations automatically during ordinary consumer builds.

The default native backend implements persistent HTTP/1, ordered pipelining, HTTP/2 with HPACK and flow control, TLS protocol negotiation, bounded streaming and admission, deadlines, graceful shutdown and restart. Apple TLS uses in-memory Security identities and Network.framework. Linux uses POSIX sockets and OpenSSL. File work uses a bounded Foundation operation queue.

The old `.nio` selection is removed; `.native` is the default. `.nativeHTTP1` remains a deprecated spelling for the native backend. Public NIO types and channel handlers are removed. Network body consumption uses asynchronous bounded streams.

See [QUALITY_REVIEW.md](QUALITY_REVIEW.md) for the expanded test inventory, coverage, stress runs, fixes and outstanding sanitizer findings.

The latest leak investigation and security fixes are recorded in [SECURITY_REVIEW.md](SECURITY_REVIEW.md). The full sanitizer suite passes with two explicit, independently reproduced toolchain exclusions; raw leak detection still reports those findings.

## Validation

Current protocol, fuzzing, coverage, sanitizer and architecture evidence is in [PROTOCOL_QUALITY_REVIEW.md](PROTOCOL_QUALITY_REVIEW.md).

| Check | Result |
| --- | --- |
| Xcode workspace build | Passed |
| macOS debug | 342 implementation tests + 5 public API tests passed |
| macOS release | 342 implementation tests + 5 public API tests passed |
| Linux debug, Swift 6.4.2 aarch64 | 344 implementation tests + 5 public API tests passed |
| Linux release, Swift 6.4.2 aarch64 | 344 implementation tests + 5 public API tests passed |
| Linux x86_64 debug and release, emulated | 344 implementation tests + 5 public API tests passed in each configuration |
| Dynamic glibc consumer (ARM64 and x86_64) | Expected Swift/glibc shared libraries; HTTP, HTTPS, HTTP/2 and ALPN passed |
| Static musl consumer (ARM64 and x86_64) | No ELF interpreter or dynamic dependencies; HTTP, HTTPS, HTTP/2 and ALPN passed |

TLS tests include uploads larger than the initial HTTP/2 flow-control window. Wire tests cover independent HTTP/2 streams, invalid initial frames, malformed settings, window overflow, and graceful GOAWAY. Raw HTTP/1 tests cover persistence, chunked bodies, trailers, limits and deadlines. Tests were rerun after reorganizing their paths.

Reproduce Linux linking with LINUX_LINKING.md. Validation used the existing `swift:latest` image (Swift 6.4.2), the matching Static Linux SDK, and musl OpenSSL 3.5.9 archives. Docker volumes retain SDK and build caches.

## Scope and remaining limitations

Expect requests receive 417. CONNECT and HTTP/1 Upgrade requests receive 501. Informational responses, tunnels, WebSockets, server push and cleartext HTTP/2 upgrades are not implemented. Exhaustive protocol conformance and fuzzing are not claimed. Only the recorded host architectures were validated.

Existing user changes remain in the working tree; no commit or publication was made. Historical review documents describe earlier stages. The sibling backup package and the example's separate SwiftHT dependency are outside WPK's dependency graph and were not removed.
