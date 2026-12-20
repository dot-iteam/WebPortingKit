# Leak and security review — 2026-11-17

This checkpoint covers WPK's native transport, HTTP framing and header validation, stream/task ownership, TLS bridge, and static-file containment. It adds no external package dependencies. It is a source review and regression campaign, not a certification of complete protocol conformance or absence of vulnerabilities.

## Follow-up review — 2026-12-19

- HTTP/1 request-line and authority parsing now bounds the number of split results before rejecting malformed input. The IPv6 parser limits the literal length before allocating group strings.
- Short reads from a queued body advance an offset. They no longer copy the entire unread tail on every read. Cancellation discards unread bytes under the same lock that checks for completion. A late error preserves the first failure or a fully drained body’s trailers.
- The OpenSSL adapter accepts only `h2` and `http/1.1` when ALPN is present. Absent ALPN is allowed only when the configured listener permits HTTP/1.1. Tests cover invalid protocol results and all three server modes.
- The static Linux build pins the OpenSSL 3.5.9 archive checksum, checks cached archives and uses a fresh extraction directory. A deliberately corrupted cached archive failed checksum verification before extraction. Alternate versions require an independently verified SHA-256 value.

See [the December checks](IMPLEMENTATION_STATUS.md#consumer-and-transport-checks--2026-12-19) for the tested configurations. The LeakSanitizer findings below are historical.

## Confirmed issues and fixes

### Follow-up: application protocol boundaries

Two additional bugs were reproduced and fixed after the sanitizer checkpoint below:

- Origin targets beginning with `//` were parsed as URI authorities, discarding the first path segment during routing and early body-limit selection. `HTTP/Values/HTTPRequestURL.swift` now explicitly represents an empty authority for these targets, preserving path segments, query strings, and percent escapes. Both routing entry points use this conversion. The URL serialization consequently includes the empty-authority prefix; use its path/query properties for the origin target rather than treating `absoluteString` as the original wire spelling.
- The single-response application API accepted informational statuses as final responses. HTTP/2 could consequently finish a stream without a final status. Response preparation now converts all 1xx application results to an empty 500 response; existing exchange cleanup terminates discarded producers. This does not add interim-response or protocol-upgrade support. See [RFC 9113 section 8.1](https://www.rfc-editor.org/rfc/rfc9113.html#section-8.1).

`ProtocolBoundaryTests` failed before these fixes (603 assertions across the initial two tests). Four regression tests now cover all 100 informational codes across three HTTP versions, producer termination, routing/body-limit agreement, and escaped path/query preservation. Xcode build-for-testing and full debug suites pass: macOS 330 implementation + 5 public API tests, Linux ARM64 332 + 5. The sanitizer, coverage, release, architecture and linking results below describe the preceding checkpoint and were not rerun for this follow-up.

Authority review: RFC 9113 section 8.3.1 does not universally require `:authority`; the existing asterisk OPTIONS behavior remains supported. Invalid authorities, duplicate Host fields, and conflicting Host/authority values remain rejected. No broader authority-normalization change was made.

Twenty repeated runs of the application-boundary, HTTP/2 security, and HTTP/2 write-failure suites also passed (`/tmp/wpk-protocol-repeat.log`).

### Earlier transport and file-security checkpoint

| Issue | Trigger and consequence | Fix and regression evidence |
| --- | --- | --- |
| HTTP/2 response producer not terminated | A HEADERS write fails before body iteration; the stream's resource cleanup callback was skipped | Always cancel the response producer on response-write errors. `headerWriteFailureTerminatesResponseProducer` failed before the fix and now verifies exactly-once cleanup |
| HTTP/2 reset bypasses handler admission | Repeated requests followed by RST_STREAM remove stream entries while cancellation-insensitive handlers remain running | Charge admission until the task actually returns: at most 16 running handlers per connection and 4096 across a backend, including disconnected connections. Tests reproduce the pre-fix bypass and verify cross-connection accounting and permit release |
| Malformed HTTP/2 request targets and authorities | Spaces, fragments, backslashes, invalid percent escapes, invalid authorities and duplicate Host fields reached URL/routing conversion | Validate with the existing wire URI/authority grammar before routing. Thirteen failing assertions demonstrated malformed-input acceptance and reset admission before the fixes |
| Static-file resolution/open race | A local actor able to modify the served tree can replace a checked file or intermediate directory with an escaping symlink before the later open | Resolve containment, open relative to an anchored root descriptor using `openat` and `O_NOFOLLOW` at every component, inspect the opened regular file with `fstat`, then stream that same descriptor. Tests replace both leaf and parent paths and verify that an already-probed file still serves its original bytes |
| Incomplete HTTP/2 writes could leave the connection reusable | An output error interrupts a frame or HEADERS/CONTINUATION sequence | Close the byte transport on write failure so later streams cannot use corrupted framing. Tests inject failures in the first and second writes |

HTTP/2 trailers also reject connection-specific `proxy-connection`/`keep-alive` fields and leading/trailing whitespace. The C OpenSSL bridge now compares the chain-add result to success explicitly instead of narrowing a `long` into `int`; strict warning compilation and Clang static analysis pass.

The previously fixed backend/listener callback retain cycle remains covered by a deallocation regression. New file ownership is separated into `HTTP/Body/HTTPFileBodySource.swift`; descriptor-based containment is in `Resources/StaticFileOpen.swift`.

HTTP/2 requirements were checked against [RFC 9113](https://www.rfc-editor.org/rfc/rfc9113.html). Descriptor-relative opening and the final-component scope of `O_NOFOLLOW` are described in the [Linux open manual](https://man7.org/linux/man-pages/man2/open.2.html); this is why the implementation opens each directory component separately.

## LeakSanitizer investigation

All remaining reports in the final raw full-suite run fall into two allocation signatures. Neither reproducer imports or links WPK:

| Reproducer/control | Raw AddressSanitizer + leak detection | With explicit baseline |
| --- | --- | --- |
| `Tools/SanitizerProbes/ReleasedWeak.swift` — fully released weak references | Pass | Pass |
| `Tools/SanitizerProbes/LiveObject.swift` — a global live object whose weak holder was released | Reports a 32-byte Swift weak-reference side table | Pass |
| `Tools/SanitizerProbes/URLSession.swift` — ten failed loopback URLSession requests, session invalidation and delayed exit | Reports FoundationNetworking URL-setup allocations in libcurl (690 bytes in this run) | Pass |
| `Tools/SanitizerProbes/Curl.zig` — direct libcurl initialization/request/cleanup control | Pass | Not needed |
| `Tools/SanitizerProbes/Cycle.swift` — deliberate strong retain cycle | Detects leak | Still detects leak |

The weak-reference control shows a reachable object's encoded side-table reference being reported as lost; this matches the class of false positives tracked in [LLVM issue 56751](https://github.com/llvm/llvm-project/issues/56751). Swift also documents [limitations of leak detection](https://www.swift.org/documentation/server/guides/memory-leaks-and-usage.html). The URLSession finding is isolated to FoundationNetworking usage in test clients; direct libcurl cleanup passed. That does not establish the exact upstream cause, and no upstream issue was filed.

`Scripts/lsan-swift-6.4.2.supp` contains just the weak-side-table allocation function and FoundationNetworking's URL setter signature. It does not suppress WPK modules, general Swift allocations, or all libcurl allocations. The baseline is opt-in and restricted to Swift 6.4.2. Swift Testing suites use `--disable-xctest` during sanitizer runs, avoiding an unused XCTest harness that separately reported allocations.

**The unsuppressed full suite still exits nonzero.** The full suite with the documented baseline passes. A focused group of 23 tests covering the new security regressions, static files, HPACK, TLS parsing, seeded mutation and body cancellation also passes with no suppressions. A broader filter that included live HTTP/2 integration tests reported only three weak-side-table allocations. Baseline exclusions can hide other allocations sharing those signatures; the retain-cycle control and explicit lifetime regressions complement rather than eliminate that limitation.

## Validation

| Check | Result |
| --- | --- |
| Xcode build including tests | Passed |
| macOS debug/release | 326 implementation + 5 public API tests passed in each configuration |
| Linux ARM64 debug/release | 328 implementation + 5 public API tests passed in each configuration |
| macOS ThreadSanitizer | Full suite passed |
| Linux AddressSanitizer with documented baseline | Full suite passed; no other sanitizer diagnostics |
| Linux unsuppressed focused regressions | 23 tests passed |
| Named-declaration coverage | macOS 583/583; Linux ARM64 596/596, including all C bridge functions |
| Repeated macOS stress | 20 successful runs of 41 tests, including 12,800 streaming requests |
| C bridge | Clang static analyzer and `-Wall -Wextra -Werror -Wconversion -Wsign-conversion -Wshadow` passed |
| ARM64 consumer linking | Dynamic glibc and fully static musl; HTTP, HTTPS, HTTP/2 and ALPN passed |

Coverage counts measure execution, not every branch or behavior. The prior x86_64 results in `QUALITY_REVIEW.md` predate this checkpoint; this checkpoint was executed on macOS and Linux ARM64. CI includes the existing native architecture matrix plus ARM64 sanitizer controls and the explicit baseline run; it has not been run remotely.

## Reproduction

Inside the pinned validation image:

```sh
bash Tools/SanitizerProbes/validate.sh
```

From the package directory on the host:

```sh
# Raw findings remain visible; expected nonzero with this toolchain's test clients.
WPK_SANITIZER=address WPK_LINUX_VOLUME=webportingkit-quality-asan \
  WPK_LINUX_IMAGE=webportingkit-swift-validation:6.4.2-zig0.17 bash Scripts/validate-linux.sh debug

# Explicit, documented toolchain baseline. Suppression counts are printed.
WPK_SANITIZER=address WPK_SANITIZER_BASELINE=1 \
  WPK_LINUX_VOLUME=webportingkit-quality-asan \
  WPK_LINUX_IMAGE=webportingkit-swift-validation:6.4.2-zig0.17 bash Scripts/validate-linux.sh debug

swift test --sanitize=thread
bash Scripts/stress-native.sh 20
```

`Tools/SanitizerProbes/validate.sh` checks expected exit codes and requires the deliberate leak to remain detectable. Use an isolated sanitizer volume to avoid mixing instrumented and normal build products.

## Security assumptions and remaining work

- The configured static root and its ancestors must be controlled by the application owner. Descriptor containment prevents symlink redirection beneath that root; it cannot prevent an authorized writer from changing the content of an already-open file or using permitted hard links.
- Cancellation is cooperative. WPK bounds outstanding HTTP/2 work and closes failed transports, but it cannot forcibly stop application code that ignores cancellation. This is not a complete defense against CPU exhaustion or all request floods.
- Swift runtime, Foundation, Dispatch and OS OpenSSL remain trusted dependencies; no new cryptography is implemented.
- Independent HTTP/2 conformance testing, coverage-guided fuzzing, and exhaustive branch coverage remain follow-up work. Existing seeded parser tests are deterministic mutation tests, not a substitute for those checks.
