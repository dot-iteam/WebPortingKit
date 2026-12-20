# Source map

`Sources/WebPortingKit` is organized by responsibility. SwiftPM recursively discovers these directories; they do not introduce package or module boundaries.

| Directory | Responsibility |
| --- | --- |
| `Application` | Application configuration, request context, error filtering, route exchange, response preparation |
| `Routing` | Route matching, handler protocols, middleware, closure adapters |
| `HTTP/Values` | Methods, versions, headers, request heads, requests, responses, body values, status codes |
| `HTTP/HTTP1` | Incremental HTTP/1 request parsing, request target validation, response framing |
| `HTTP/Body` | Bounded asynchronous streams, buffering, file streams, typed body decoding |
| `HTTP/Headers` | Cookie parsing/serialization, cache validators, dates, MIME types, header helpers |
| `HTTP/Responses` | Byte array, Data and JSON response builders |
| `Forms/URL` | URL-encoded form parsing and Decoder containers |
| `Forms/Multipart` | Multipart parsing, values, streaming, Decoder containers |
| `Resources` | Safe file paths, descriptor-relative containment, file probes, bundle/embedded resources, blocking file I/O |
| `Server` | Public server configuration, central HTTP/HTTPS endpoint policy, limits, lifecycle contract |
| `Transport/Native` | Connection admission, deadlines, request reading, HTTP connection serving |
| `Transport/POSIX` | Socket configuration, nonblocking listener and connection operations |
| `Transport/Apple` | Network.framework listener and connection operations |
| `HTTP/HTTP2` | Frames, stream state, request handling, response handling, flow control, extended CONNECT byte streams |
| `HTTP/HTTP2/HPACK` | Header tables, bounded decoder, Huffman decoding, literal encoder |
| `TLS/Apple` | In-memory Security identities and Network.framework TLS options |
| `TLS/OpenSSL` | System OpenSSL context, session ownership, asynchronous TLS byte transport |
| `Transport/TCP.swift` | Shared public TCP listener, connection and error types |
| `Transport/Windows`, `TLS/Windows` | Swift ownership of IOCP and Schannel state |
| `Native/Windows` | Zig Winsock, IOCP, Schannel, CNG and Windows file operations |
| `Native/Linux` | Zig OpenSSL binding and explicit OpenSSL ABI declarations |
| `Sources/CWPKOpenSSL` | Swift module map and OpenSSL bridge declarations |
| `Sources/CWPKWindows`, `Sources/CWPKPOSIX` | Swift module maps and platform declarations |
| `Scripts/build-embedded-windows.ps1` | Windows Embedded SDK selection, whole-module compilation and linking |
| `Scripts/WindowsEmbeddedUnicode.ps1` | Preparation and verification of the shared per-user Unicode library |
| `Plugins/WPKNativeBuild` | Automatic SwiftPM build-tool plugin for native Zig bindings |
| `Plugins/WPKBuildPlugin` | Optional command plugin with option validation, tool discovery, native archive caching and Embedded runtime configuration |
| `TLS` | Server key/certificate identity values and TLS implementations |

## Consumer validation

`Scripts/check-quick-start.py` builds the README and DocC example as an independent package. `Tools/ApplicationSmoke` checks more routes and lifecycle behavior across platforms. `Scripts/linux-validation-image.sh` selects the Docker image for the standard and Embedded Linux runners.

## Linux linking requirements

Both dynamic Swift runtime + glibc and static Swift runtime + musl are requirements. A passing glibc test run does not establish static support. Static validation must compile a consuming executable with the matching Swift Static Linux SDK, inspect its ELF dependencies, and run it without Swift/glibc shared libraries.

OpenSSL is an allowed OS dependency. A fully static TLS executable must link an OpenSSL archive built for the same musl target; a glibc OpenSSL library cannot be reused for that purpose.

## Dependency boundary

There are no external package dependencies. The default server uses native OS networking, WPK-owned HTTP/1, HTTP/2 and HPACK, platform TLS, and Foundation-backed file work. Swift standard libraries, Foundation and Dispatch remain toolchain dependencies. OpenSSL is linked as an OS library on Linux; no crypto implementation is bundled.

Tests are grouped under `Tests/WebPortingKitTest` by application, HTTP, transport, TLS, resources and forms. `Tests/WebPortingKitAPITests` checks the public import boundary. `Tools/LinuxSmoke` is an independent consuming executable used by the Linux linking scripts.

`Tools/SanitizerProbes` isolates toolchain allocation reports without importing WPK and includes a deliberate leak control. `Scripts/lsan-swift-6.4.2.supp` is an opt-in baseline, not a default suppression of raw findings.

`Tools/ProtocolFuzz` contains the libFuzzer entry point compiled with production parser sources by `Scripts/fuzz-protocol.sh`. HTTP token grammar lives in `HTTP/Values/HTTPToken.swift`, independently of cookie helpers. `Scripts/conformance-http2.sh` runs the pinned external h2spec test tool and requires all 147 checks to pass, without introducing a framework dependency. Closed-stream regressions live in `Tests/WebPortingKitTest/HTTP/HTTP2/HTTP2ClosedStreamTests.swift`; bounded socket shutdown tests live in `Tests/WebPortingKitTest/Transport/POSIXFinishTests.swift`.

Connection endpoint API: `Application/HTTPApplication+Endpoints.swift`, `Routing/HTTPEndpointResult.swift`, and `HTTP/Connection/`. Upgrade validation lives in `HTTP/HTTP1/HTTP1UpgradeHandshake.swift`; HTTP/1.1 transport ownership lives in `Transport/Native/NativeConnectionUpgrade.swift`. HTTP/2 extended CONNECT negotiation and per-stream byte transport live in `HTTP/HTTP2/HTTP2LiveConnection.swift`.

Paired listeners and lifecycle coordination live in `Transport/Native/HTTPConfiguredServerBackend.swift`. Policy evaluation lives in `Server/HTTPTransportPolicy.swift`; loaded X.509 validity dates are read by `TLS/TLSCertificateValidity.swift`.
