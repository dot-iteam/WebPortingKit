# Response latency investigation — 2026-11-20

Reproduced an approximately 40 ms HTTP/1.1 keep-alive stall on Linux. The minimal response path now completes in approximately 0.2 ms median in that same setup. This is a measured improvement for the smoke endpoint, not a guarantee for every application request.

## Changes

- Disable Nagle buffering for accepted POSIX TCP sockets (`TCP_NODELAY`) and Apple Network TCP options (`noDelay`). Small HTTP frames and live writes should not wait for TCP coalescing.
- Combine HTTP/1 headers, a small buffered body, and its framing terminator into one transport send. The body must fit both 16 KiB and the configured response chunk limit. This removes a separate asynchronous send/completion for typical small responses.
- Preserve the existing streamed and large-body paths, body limits, trailer validation, deadlines, cancellation and middleware. No security or protocol validation layers were removed.
- Allow the portable smoke consumer to build on macOS 14+ for comparisons.
- Add a dependency-free HTTP/1.1 latency probe and regression tests for one-write responses (including supported trailers) and bounded large-body writes.

## Measurements

All values are milliseconds for receiving the complete response body, including client overhead. The endpoint returns `wpk-linux-ok`. Each run warms up with 30 requests, then measures 500 requests on one reused connection, 200 requests on fresh connections, and 100 requests per worker across 16 workers. Results are retained in [the raw JSON](latency-2026-11-20.json).

| Environment / workload | Before p50 | Before p99 | After p50 | After p99 |
| --- | ---: | ---: | ---: | ---: |
| Linux ARM64 static release, reused connection | 42.503 | 46.281 | 0.202 | 0.287 |
| Linux ARM64 static release, fresh connections | 0.290 | 0.469 | 0.310 | 3.325 |
| Linux ARM64 static release, 16 concurrent clients | 41.103 | 47.694 | 1.666 | 8.322 |
| macOS release, reused connection | 0.112 | 0.211 | 0.139 | 0.331 |
| macOS release, fresh connections | 0.259 | 0.438 | 0.410 | 0.699 |
| macOS release, 16 concurrent clients | 0.883 | 2.735 | 0.846 | 3.279 |

A second optimized Linux run measured reused-connection p50 **0.197 ms**, p99 **0.424 ms**, maximum **2.284 ms** (500/500 below 5 ms). Fresh-connection p99 was **0.375 ms**. With 16 concurrent clients, p99 was **7.396 ms**, maximum **11.024 ms**, and 92/1,600 requests exceeded 5 ms. macOS did not reproduce the original stall; its small timing differences do not establish an improvement.

The Linux server ran natively as an ARM64 static musl executable in Docker Desktop. Its Python client ran under x86_64 emulation in the same container network namespace; this adds client/scheduler overhead, especially with concurrent Python threads. Both before and after used this arrangement. The baseline was the preserved static size-test executable; the optimized executable was rebuilt with Swift 6.4.2 and the same static SDK. The before executable was symbol-stripped, whereas the after executable retains symbols. macOS used a native Python client and native release executable. These are loopback measurements, not remote-network or production load results.

The roughly 40 ms plateau on reused Linux connections, its absence on fresh connections, and its disappearance after these changes are consistent with the interaction between separate small writes, Nagle buffering and delayed acknowledgments. No packet capture was taken, so this mechanism is an inference from the code and measurements. Both optimizations were measured together rather than independently.

The actual `MyExecutable` website root was also built in release mode and measured after the changes on macOS. Reused connections measured p50 **0.140 ms**, p99 **0.230 ms**, maximum **0.694 ms**. With 16 concurrent clients, p99 was **2.863 ms** and maximum **4.058 ms**. All 2,300 measured responses across the three workloads were below 5 ms. This is an after-only check, not a before/after claim for the website. It measures the root HTML response, not subsequent browser asset requests or rendering.

## Validation and limits

- Xcode build including tests passed.
- macOS full suite: 391 implementation + 9 public API tests passed.
- Linux ARM64 full suite: 393 implementation + 9 public API tests passed.
- Static musl consumer checks: HTTP, HTTPS, HTTP/2 and ALPN passed.
- The new transport tests verify small buffered responses use one send, supported trailers retain correct chunk framing, and larger bodies retain bounded sends. Existing suites cover HEAD, suppressed bodies, cancellation, body budgets and live connections.

The benchmark measures HTTP/1.1. TLS and HTTP/2 correctness were checked, but their latency was not benchmarked here. The user's original browser/network/endpoint measurement details have not been supplied. Arbitrary handler work, database calls, DNS, TLS handshakes, client scheduling and remote latency can exceed 5 ms; this work does not impose a hard response-time guarantee.

Run from the package directory:

```sh
swift build --disable-sandbox --package-path Tools/LinuxSmoke -c release
python3 Scripts/benchmark-http-latency.py Tools/LinuxSmoke/.build/release/LinuxSmoke
# Against an existing local application, validating a 200 response:
python3 Scripts/benchmark-http-latency.py 8080 --path /
```

Use the same endpoint, release configuration and client location for comparisons. The benchmark launches and terminates only its own executable; when given a port, it leaves the existing server running.
