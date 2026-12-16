# Protocol, architecture and quality checkpoint — 2026-11-17

This checkpoint completes the requested protocol testing, x86_64 linking validation, and refreshed quality checks. It supersedes earlier test counts. WPK still has no external Swift package dependencies; h2spec and libFuzzer are development tools only.

## Confirmed fixes

- HEADERS received after the remote END_STREAM now produce STREAM_CLOSED (5), rather than PROTOCOL_ERROR (1).
- Opening a previously skipped stream identifier now produces a connection-level PROTOCOL_ERROR. Skipped identifier ranges are tracked separately from previously opened streams. History is capped at 256 disjoint ranges; exceeding that resource policy closes the connection with ENHANCE_YOUR_CALM (11). Sequential stream identifiers do not consume this history. Regression tests first failed for both bugs, then passed with the fixes.
- CI now explicitly selects Bash, enabling pipeline failure propagation so `tee` cannot hide failed tests. GitHub documents the difference between unspecified shells and explicit Bash in its [workflow syntax reference](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax).
- Reset ownership is retained before cancelling stream tasks. Cancelled work cannot emit duplicate resets or reply with RST_STREAM after a peer reset. Late locally-reset headers still update HPACK, and late DATA refunds connection credit. Peer-reset and normally completed streams receive connection-level STREAM_CLOSED for invalid HEADERS. Reset history is bounded to 256 identifiers; exhaustion closes the connection with ENHANCE_YOUR_CALM.
- Error shutdown sends GOAWAY, finishes TLS, then half-closes the POSIX write side. Unread input is drained with a 64 KiB cap and a fixed 100 ms deadline. This avoids losing the final error to TCP reset in the reproduced oversized-frame case, without indefinite shutdown waits. Cancellation and concurrent I/O still force closure.

HTTP token grammar moved from the cookie helper file to `HTTP/Values/HTTPToken.swift`, allowing the production parsers to be compiled independently for fuzzing without exposing new APIs or duplicating grammar.

## Independent protocol checks

[h2spec 2.6.0](https://github.com/summerwind/h2spec/tree/v2.6.0) runs all 147 strict HTTP/2 and HPACK checks against the TLS smoke server. Its Linux archive is pinned by SHA-256 in `Scripts/conformance-http2.sh`. Raw reports are retained:

| Target | Raw result | Report |
| --- | --- | --- |
| Linux x86_64 dynamic glibc | 147 passed, 0 failed, 0 skipped | [XML](Reports/conformance-linux-x86_64.xml) |
| Linux ARM64 static musl | 147 passed, 0 failed, 0 skipped | [XML](Reports/conformance-linux-arm64.xml) |

Both former exceptions are removed. See [RFC 9113](https://www.rfc-editor.org/rfc/rfc9113.html#section-5.1) for closed-stream behavior. `Scripts/h2spec-report.py` requires all 147 cases and rejects every failure, skip, and incomplete run. Its four unit tests include rejection of the formerly allowed closed-stream failure. The runner propagates the raw failure status and validates successful XML reports. Passing this suite does not establish exhaustive protocol or security correctness.

## Fuzzing and stress

`Tools/ProtocolFuzz/ProtocolFuzz.swift` uses [Swift's libFuzzer integration](https://github.com/swiftlang/swift/blob/main/docs/libFuzzerIntegration.md) with AddressSanitizer. It exercises HTTP/1 parsing, HPACK including dynamic-table reuse, and HTTP/2 request/trailer field validation. It compiles the production files directly, bounds inputs to 64 KiB, and preserves generated corpus and crash artifacts outside the package.

Linux ARM64 Swift 6.4.2 completed **5,927,135 inputs in 121 seconds**, with no sanitizer finding, crash, or timeout and no sanitizer suppressions. This is a bounded campaign, not exhaustive fuzzing. The installed Apple compiler does not support `-sanitize=fuzzer`; use the Linux validation image.

`HTTP2StateMutationTests` adds 1,000 deterministic fragmented frame-sequence mutations to every full test run, checking termination, stream cleanup, bounded history, receive credit, and valid output framing. Existing tests cover flow-control waiting, cancellation and graceful shutdown. Twenty repeated runs of the 53-test transport/HTTP2/cancellation selection passed, including 20,000 sequence mutations.

## Validation matrix

| Check | Result |
| --- | --- |
| Xcode build including tests | Passed |
| macOS debug and release | 342 implementation + 5 public API tests passed in each |
| Linux ARM64 debug and release | 344 implementation + 5 public API tests passed in each |
| Linux x86_64 debug and release | 344 implementation + 5 public API tests passed in each |
| macOS ThreadSanitizer | Full 347-test suite passed |
| Linux ARM64 AddressSanitizer with documented baseline | Full 349-test suite passed |
| Linux ARM64 raw AddressSanitizer | Nonzero; only the two previously isolated allocation signatures remain |
| Dynamic Swift + glibc, ARM64 and x86_64 | ELF dependencies, HTTP, HTTPS, HTTP/2 and ALPN passed |
| Static Swift + musl, ARM64 and x86_64 | No ELF INTERP or NEEDED entries; HTTP, HTTPS, HTTP/2 and ALPN passed |

Linux uses Swift 6.4.2, its matching static SDK, and musl OpenSSL 3.5.9. Local x86_64 execution is emulated on the ARM64 host; native architecture CI remains configured but has not been run remotely. ELF inspection confirms the x86_64 static executable's machine type.

Raw leak detection reports Swift weak-reference side tables and FoundationNetworking URL setup allocations: 17 and 131 stack groups respectively, with no other stack category. This does not establish universal leak freedom. The baseline and independent controls remain documented in [SECURITY_REVIEW.md](SECURITY_REVIEW.md).

| Coverage | Named declarations exercised | All instrumented functions |
| --- | --- | --- |
| [macOS](Reports/coverage-macos.md) | 587/587 | 1040/1077 |
| [Linux ARM64](Reports/coverage-linux.md) | 600/600 | 1039/1074 |
| [Linux x86_64](Reports/coverage-linux-x86_64.md) | 600/600 | 1039/1074 |

Named declaration hits do not establish full branch coverage. Reports retain all unhit compiler-generated functions.

## Repeatable checks

- `bash Scripts/fuzz-protocol.sh` runs the 120-second coverage-guided campaign in a Linux Swift toolchain. `WPK_FUZZ_OUTPUT` selects persistent corpus/artifact storage; `WPK_FUZZ_SECONDS` changes duration.
- `bash Scripts/conformance-http2.sh /path/to/LinuxSmoke` runs strict h2spec in Linux x86_64 and requires Python 3 for complete-report validation. No compatibility exceptions are accepted; raw XML/logs remain available in `WPK_CONFORMANCE_OUTPUT`.
- `bash Scripts/validate-linux.sh debug` and `release` run full suites; `WPK_COVERAGE=1` exports coverage. `Scripts/coverage-report.py --require-named-functions` gates named declaration coverage.
- `Scripts/validate-linux-linking.sh` verifies each linking mode. An optional `WPK_LINKING_SOURCE` permits a pre-staged checkout named `WebPortingKit`, useful when emulated archive extraction is unavailable. The default still makes a fresh source snapshot.
- `.github/workflows/quality.yml` includes report-gate tests, coverage-guided fuzzing, strict h2spec without exceptions, and corpus/report artifacts, alongside debug/release, stress, sanitizer controls, ASan baseline and both linking modes on native Linux runners. Pipeline failures propagate. No workflow was published or run remotely.

Local detailed logs use `/tmp/wpk-quality-*`, `/tmp/wpk-amd64-quality-final.log`, `/tmp/wpk-amd64-linking-final.log`, `/tmp/wpk-h2spec-amd64.log`, and `/tmp/wpk-fuzz-linux.log`. Docker volumes retain build caches and the fuzz corpus. No commit or push was performed.

## Limitation follow-up

Seven regression tests cover reset ownership, bounded reset history, HPACK/credit preservation, final socket output, silent peers, and cancellation. The first three closed-stream tests reproduced failures before the fix. Final validation logs are `/tmp/wpk-drain-*`; all full debug/release suites, both architectures and linking modes, Xcode, 20 stress repetitions, TSan, and baseline ASan passed. Raw ASan still reports only the two independently reproduced upstream signatures (46,037 bytes across 1,997 allocations). Standalone controls were rerun: released weak references and direct libcurl pass raw; the live-object weak-reference and URLSession probes reproduce findings without WPK; the deliberate reference cycle still fails with exclusions enabled. No additional suppression was added. Fixing those upstream implementations remains outside this framework change.
