# WebPortingKit on Windows

## Standard Swift

On Windows 11 or Windows Server 2022 and later, build the same SwiftPM
`WebPortingKit` product from a Visual Studio developer shell with Zig 0.17.0 or newer.
The Windows backend in `Native/Windows` uses Winsock overlapped TCP sockets
and an I/O completion port. Zig also owns the Schannel, CNG, and file-handle
bindings. Swift calls it through the ABI declarations in
`Sources/CWPKWindows/WPKWindows.h`.
For TLS, use the existing PEM identity API and select `.http1`, `.http2`, or
`.negotiated1to2`. Schannel implements TCP record protection and negotiates
`h2` and `http/1.1` through ALPN under Windows TLS policy. The configured
minimum is TLS 1.2.

The certificate chain starts with the leaf. The Windows backend accepts
unencrypted PKCS#8, RSA PKCS#1, and SEC1 keys with a named curve. Crypt32 imports
the chain into a temporary certificate store. CNG verifies the private key's
public component against the leaf and imports the private key into a uniquely
named, non-exportable container for Schannel. Normal shutdown removes the
container after the last session releases its credentials. Process termination
before cleanup can leave that container in the user's key store.

Use an HTTP/2-capable curl for the TLS integration tests. Set
`WPK_TEST_CURL` to the full path of that executable when the system curl
lacks HTTP/2 support.

```powershell
.\Scripts\build-windows.ps1
.\Scripts\build-windows.ps1 -Command test
```

The wrapper builds the Zig archive, passes it to SwiftPM, and keeps the
application's manifest and `import WebPortingKit` unchanged. Use the same
wrapper from a consuming package directory. Pass `-Zig` when Zig is outside
`PATH` and `-SwiftArguments` for options such as `--product` or `--filter`.
`-Command test` runs Zig lifecycle and bounds tests as well as Swift tests.

Swift owns aligned storage for sockets, pending operations and Schannel
sessions. Each suspended Swift call keeps its storage alive through IOCP
completion. Zig borrows these buffers and uses stack locals for scratch
space. Winsock, SSPI and CNG manage their internal resources. Close cancels outstanding operations, and the backend accepts
one pending accept, one read, and one writer per socket. Schannel buffer views
are checked against the allocation lent to SSPI before Swift copies record
data. Static file opens reject device names and alternate streams and verify
containment using the canonical path of the opened handle.

## Embedded Swift

Install the [win-embedded-swift](https://github.com/dot-iteam/win-embedded-swift)
Swift 6.4.2 concurrency profile for the current Windows target. Its setup
requires the matching Swift source and LLVM include directories. From the
consuming package directory, run the Windows build helper in the developer
shell. It selects the target from that shell and links the provisioned
Embedded runtime archives and the Zig Winsock archive. Pass the Swift 6.4.2 source tree used for SDK setup
so the helper can build the Unicode tables used by Swift strings. It compiles
the package and consumer in one whole module on Windows for correct COFF
protocol-witness linking. The consumer can keep its normal `import WebPortingKit`.

```powershell
..\WebPortingKit\Scripts\build-embedded-windows.ps1 -Source .\Sources\MyServer\Main.swift -SwiftSource C:\src\swift -Output .\MyServer.exe
```

Run the loopback example from `Tools/ApplicationSmoke`.

```powershell
..\..\Scripts\build-embedded-windows.ps1 -Source .\Sources\ApplicationSmoke\Smoke.swift -SwiftSource C:\src\swift -Output .\ApplicationSmoke.exe
.\ApplicationSmoke.exe
```

From another terminal, run `..\..\Scripts\check-application.ps1` from the same directory to test GET, POST and the other routes.

`TCPListener`, `TCPConnection`, and `HTTP1Connection` use the
same Swift names on all platforms. Windows also accepts the previous
`WindowsTCPListener`, `WindowsTCPConnection` and `WindowsTCPError` aliases. The portable path handles HTTP/1 on a TCP
connection. Both modes use `HTTPApplication` and `HTTPServer` for routing. Standard Swift also provides Schannel TLS and HTTP/2. MsQuic and HTTP/3 are covered by the
[Windows HTTP/3 plan](HTTP3_WINDOWS_PLAN.md).
