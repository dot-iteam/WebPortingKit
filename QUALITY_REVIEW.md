# Quality checkpoint — 2026-11-17

Superseded for current leak/security results by [SECURITY_REVIEW.md](SECURITY_REVIEW.md). The counts and unresolved findings below describe the earlier checkpoint.

## Changes

- HTTP/2 stream window errors reset the offending stream without terminating unrelated streams; rejected DATA refunds connection credit.
- Graceful peer GOAWAY drains active work. PRIORITY errors use the appropriate stream scope.
- Fragmented header blocks have a fixed deadline. Cancellation releases a response writer waiting for window credit.
- Listener callbacks capture the backend weakly. A lifetime regression verifies a retained callback cannot keep a stopped server alive.
- Linux curl integration captures output in a temporary file, avoiding a Foundation pipe-read trap observed under x86_64 emulation.

Flow-control and GOAWAY behavior follows [RFC 9113 sections 6.8–6.9](https://www.rfc-editor.org/rfc/rfc9113.html#section-6.8). Tests include cases observed failing before the fixes.

## Test organization and coverage

Tests remain divided by responsibility: HTTP/HTTP2 frame, field, body and flow-control tests; TLS PEM/DER tests; Transport admission, listener and streaming stress tests; HTTP/Body cancellation tests; Regressions seeded parser mutations; Application public-function coverage.

Full instrumented runs exercise **580/580 named declarations on macOS** and **593/593 on Linux ARM64**, including all 13 C bridge functions. These counts include named accessors and initializers but exclude compiler-generated closures and variable initialization expressions. The raw inventories retain uncovered entries: see [macOS](Reports/coverage-macos.md) and [Linux](Reports/coverage-linux.md). Function execution does not prove every branch or input is correct. Platform-conditional declarations require both runs.

`Scripts/coverage-report.py --require-named-functions` fails on missing named declarations. Its two Python regression tests verify both passing and failing inventories. `.github/workflows/quality.yml` configures native ARM64 and x86_64 Linux debug/release, coverage, repeated stress and both linking modes; the workflow has not been run remotely.

## Recorded validation

| Check | Result |
| --- | --- |
| Xcode build including tests | Passed |
| macOS debug and release | 315 implementation + 5 public API tests passed |
| Linux ARM64 debug and release | 317 implementation + 5 public API tests passed |
| Linux x86_64 debug and release, Docker emulation | 317 implementation + 5 public API tests passed |
| Repeated macOS stress | 20 successful runs; 12,800 streaming requests across Apple and POSIX transports |
| ThreadSanitizer on macOS | Earlier 314 implementation + 5 public API tests passed; before the final weak-callback fix |
| ARM64 glibc and static musl consumers | ELF linking, HTTP, HTTPS, HTTP/2 and ALPN passed after final production fix |
| Linux AddressSanitizer with leak detection | Failing; see below |

Stress runs exercise concurrent admission, shutdown, cancellation, HTTP/2 serialization and window handling. Parser tests use 3,000 deterministic mutations across HTTP/1, HPACK and DER; these are not coverage-guided fuzzing. TLS interoperability uses curl, including HTTP/2 and ALPN.

## Sanitizer findings and limits

LeakSanitizer exposed a backend/listener callback retain cycle, now fixed with weak captures and a deallocation regression. A second run no longer reports that retained backend graph, but still exits unsuccessfully: it reports XCTest allocations, FoundationNetworking/libcurl allocations, and Swift weak-reference side-table allocations with POSIX and HTTP/2 call sites. These remaining reports are unresolved and are not suppressed or counted as a clean sanitizer pass. The final regression and curl-helper change were added after that sanitizer run.

Independent exhaustive HTTP/2 conformance, coverage-guided fuzzing and complete branch coverage remain unverified. Static musl executes the consumer smoke checks; the Swift Testing suite runs against glibc. No dependencies were added to WPK.

## Reproduction

```sh
swift test --enable-code-coverage
python3 Scripts/coverage-report.py --require-named-functions --label macOS --output Reports/coverage-macos.md PATH_TO_COVERAGE_JSON
python3 Scripts/test-coverage-report.py
bash Scripts/stress-native.sh 20
WPK_COVERAGE=1 WPK_LINUX_IMAGE=webportingkit-swift-validation:6.4.2-zig0.17 bash Scripts/validate-linux.sh debug
WPK_SANITIZER=address WPK_LINUX_IMAGE=webportingkit-swift-validation:6.4.2-zig0.17 bash Scripts/validate-linux.sh debug
```

For the pinned image, Static Linux SDK and musl OpenSSL build, see [LINUX_LINKING.md](LINUX_LINKING.md). Use separate scratch paths/volumes for sanitizer and ordinary builds. Sandbox-constrained hosts may need SwiftPM `--disable-sandbox`. The local x86_64 emulated image required its source snapshot to be copied by a native ARM64 container before testing from the Docker volume; native CI runners do not use this workaround.
