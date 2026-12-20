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

### Toolchain selection

Use a developer shell for the installed Swift architecture with the MSVC C++ workload and Windows SDK active. From the consuming package directory run `swift build` or `swift run MyServer`. SwiftPM compiles and links the Zig bindings automatically.

With several Visual Studio products installed, Swift Build can select one without C++ tools. We reproduced a missing `setjmp.h` on Windows 11 ARM64 with Swift 6.4.2 and 6.4.4. In that case, use the command plugin from the same developer shell.

```powershell
swift package wpk-build --product MyServer
```

Launch the executable at the printed `WPK_BUILD_ARTIFACT` path. Add `--configuration release` for a release build. The plugin forwards the shell's selected MSVC and Windows SDK paths to the default SwiftPM build system. It leaves the manifest and system settings unchanged.

If your toolchain still needs the legacy build system, `swift run --build-system native MyServer` is a fallback. Swift 6.4.2 warns that this option is deprecated.

### Testing the checkout

Use an HTTP/2-capable curl for the TLS integration tests. Set
`WPK_TEST_CURL` to the full path of that executable when the system curl
lacks HTTP/2 support. Run these commands from the WebPortingKit repository root.

```powershell
.\Scripts\build-windows.ps1 -Command test
```

The wrapper runs Zig lifecycle and bounds tests and the Swift suites. It compiles the SDK's Swift Testing interfaces in a temporary directory when present so the compiler inherits the developer shell's header paths. Pass `-SwiftArguments` for test filters or `-UseNativeBuildSystem` to explicitly select the legacy backend.

To validate the Zig declarations against the SDK, run `python Scripts/validate-native-abi.py windows aarch64` or use `x86_64`.

Swift owns aligned storage for sockets, pending operations and Schannel
sessions. Each suspended Swift call keeps its storage alive through IOCP
completion. Zig borrows these buffers and uses stack locals for scratch
space. Winsock, SSPI and CNG manage their internal resources. Close cancels outstanding operations, and the backend accepts
one pending accept, one read, and one writer per socket. Schannel buffer views
are checked against the allocation lent to SSPI before Swift copies record
data. Static file opens reject device names and alternate streams and verify
containment using the canonical path of the opened handle.

## Embedded Swift

Use the same `Package.swift`, `import WebPortingKit`, `HTTPApplication` and routes as in the [quick start](README.md#quick-start).

### Prepare once per toolchain and target

Install the [win-embedded-swift](https://github.com/dot-iteam/win-embedded-swift) concurrency profile with `setup --concurrency` for the active Swift release and target. Its setup requires matching Swift sources and LLVM headers. The configuration tested here uses Swift 6.4.2. Open an ARM64 or x64 Visual Studio developer shell for your target. From a package that depends on WebPortingKit, point the plugin at the same trusted Swift release checkout.

```powershell
swift package wpk-build --prepare-embedded --swift-source C:\src\swift
```

This builds the Unicode tables used by Swift strings and prints `WPK_UNICODE_ARCHIVE`. The library and manifest live under `%LOCALAPPDATA%\WebPortingKit\Unicode`, outside the package and SDK. Projects using the same compiler, SDK, architecture, runtime libraries and preparation script share the entry. The helper checks its SHA-256 digest before linking. A missing or damaged entry or a changed toolchain may require running preparation again. Use a trusted local cache. The digest detects corruption and does not authenticate files replaced by another process running as your user.

### Build a consumer

```powershell
swift package wpk-build --embedded --product MyServer
```

Launch the executable at `WPK_BUILD_ARTIFACT`. This step needs the installed concurrency profile and tools. The Swift source checkout can be removed after preparation. To prepare and build in one command, append `--swift-source C:\src\swift` to the build command. For a custom installation, pass the same `--resource-directory` and `--windows-sdk` paths during preparation and builds.

The plugin selects the target from the developer shell and links the Embedded runtime, Unicode and Zig Winsock archives. It compiles WebPortingKit and the executable's Swift files as one module for COFF protocol-witness linking. It does not process additional package dependencies, resources or other plugins. Builds default to size optimization. Pass `--configuration debug` for debug symbols and no optimization.

### Verify the setup

From the WebPortingKit repository root, test the cache in an isolated temporary directory and run the README consumer in both modes. Use `--windows-build-system plugin` when you need the shell's toolchain paths.

```powershell
.\Scripts\test-embedded-windows.ps1 -SwiftSource C:\src\swift
python Scripts/check-quick-start.py --windows-build-system plugin --embedded
```

To run the larger loopback example from `Tools/ApplicationSmoke`, use `swift package wpk-build --embedded --product ApplicationSmoke`. Start the printed executable, then run `..\..\Scripts\check-application.ps1` from a second terminal in that directory.

`TCPListener`, `TCPConnection`, and `HTTP1Connection` use the
same Swift names on all platforms. Windows also accepts the previous
`WindowsTCPListener`, `WindowsTCPConnection` and `WindowsTCPError` aliases. The portable path handles HTTP/1 on a TCP
connection. Both modes use `HTTPApplication` and `HTTPServer` for routing. Standard Swift also provides Schannel TLS and HTTP/2. MsQuic and HTTP/3 are covered by the
[Windows HTTP/3 plan](HTTP3_WINDOWS_PLAN.md).
