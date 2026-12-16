# Linux runtime and C library choices

Standard Swift consumers can choose either of two Linux linking configurations for the native HTTP/1, HTTP/2, and TLS implementation. For the shared HTTP/1 connection API compiled in Embedded mode, see [Embedded Swift builds on Linux](README.md#embedded-swift-builds-on-linux).

| Build | Swift runtime | C library | OpenSSL |
| --- | --- | --- | --- |
| Normal Linux SwiftPM build | Dynamic | glibc | System shared libraries |
| Swift Static Linux SDK build | Static | musl | Static archives built for that SDK and architecture |

There are no external Swift package dependencies. Foundation and Dispatch come from the Swift toolchain. Linux TLS uses the Zig bridge in `Native/Linux/openssl.zig` and the system OpenSSL ABI. A static executable necessarily includes linked OpenSSL archive code.

## Dynamic build

Install the distribution's OpenSSL development package, then build a consuming executable normally:

```sh
swift build -c release
```

`Scripts/validate-linux.sh debug` and `release` run the full Linux tests in Docker. See README for the validation image with curl, OpenSSL headers and make.

## Regenerating the Zig binding

SwiftPM assembles the checked-in Linux x86-64 and ARM64 sources under
`Sources/CWPKOpenSSL`. Ordinary consumers use the standard Swift build.
Maintainers need Zig 0.17.0 or newer to regenerate them. The bridge uses
OpenSSL's opaque context and session handles directly. Zig owns no heap
allocations. OpenSSL manages its own contexts, keys and memory BIOs.

Run `Scripts/generate-openssl.sh` with the include directories of a Linux
OpenSSL 3 installation, for example `-I/usr/include -I/usr/include/aarch64-linux-gnu`
on ARM64 Ubuntu. Run the Linux tests after regeneration. Both supported targets
use the same LP64 ABI for these declarations.

## Static SDK and OpenSSL

Use a Static Linux SDK matching the compiler exactly. The validated configuration is Swift 6.4.2, aarch64, SDK `swift-6.4.2-RELEASE_static-linux-0.1.0`, and OpenSSL 3.5.9. Other architectures/toolchains require their own validation.

From macOS, with the validation image built as described in README:

```sh
docker run --rm \
  --mount type=volume,source=webportingkit-swift-sdks,target=/root/.swiftpm/swift-sdks \
  webportingkit-swift-validation:latest \
  swift sdk install \
  https://download.swift.org/swift-6.4.2-release/static-sdk/swift-6.4.2-RELEASE/swift-6.4.2-RELEASE_static-linux-0.1.0.artifactbundle.tar.gz \
  --checksum 3786b179936d9cc9e266dd506bd1654176358d7b25288e243359f4d17cc4dc5a

docker run --rm \
  --mount "type=bind,source=$PWD,target=/input,readonly" \
  --mount type=volume,source=webportingkit-musl-validation,target=/validation \
  --mount type=volume,source=webportingkit-swift-sdks,target=/root/.swiftpm/swift-sdks \
  -e WPK_MUSL_SYSROOT=/root/.swiftpm/swift-sdks/swift-6.4.2-RELEASE_static-linux-0.1.0.artifactbundle/swift-6.4.2-RELEASE_static-linux-0.1.0/swift-linux-musl/musl-1.2.5.sdk/aarch64 \
  webportingkit-swift-validation:latest bash /input/Scripts/build-musl-openssl.sh
```

The OpenSSL script verifies the release archive against its published SHA-256, compiles static libraries using the SDK's musl sysroot, and installs them in `/validation/openssl-musl`. It uses Linux kernel headers from the validation image without mixing glibc headers into musl compilation. Override `WPK_ARCH`, `WPK_MUSL_SYSROOT`, `WPK_OPENSSL_VERSION`, and `WPK_OPENSSL_PREFIX` for a different matched environment.

A consumer build inside that environment uses:

```sh
swift build -c release --swift-sdk aarch64-swift-linux-musl \
  -Xcc -I/validation/openssl-musl/include \
  -Xlinker -L/validation/openssl-musl/lib
```

Do not substitute a glibc-built OpenSSL library in this command.

## Verify the resulting executable

From the WPK package directory, run each mode:

```sh
for mode in glibc musl; do
  docker run --rm --init \
    --mount "type=bind,source=$PWD,target=/input,readonly" \
    --mount type=volume,source=webportingkit-musl-validation,target=/validation \
    --mount type=volume,source=webportingkit-swift-sdks,target=/root/.swiftpm/swift-sdks \
    webportingkit-swift-validation:latest bash /input/Scripts/validate-linux-linking.sh "$mode"
done
```

The script builds `Tools/LinuxSmoke` as a separate consumer. For glibc it requires `libswiftCore.so` and `libc.so.6` in ELF dependencies. For musl it rejects any ELF interpreter or `NEEDED` shared-library entry. It then runs the executable and checks cleartext HTTP, OpenSSL HTTPS, HTTP/1.1 and HTTP/2 ALPN using curl. Source snapshots and build outputs stay in a dedicated Docker volume. Linking runs share a lock.

These checks verify executable linkage and interoperability on the tested architecture. They do not imply full HTTP conformance or validate every deployment environment.
