# Linux runtime and C library choices

Standard Swift consumers can choose either of two Linux linking configurations for the native HTTP/1, HTTP/2, and TLS implementation. For the shared HTTP/1 connection API compiled in Embedded mode, see [Embedded Swift builds on Linux](README.md#embedded-swift-builds-on-linux).

| Build | Swift runtime | C library | OpenSSL |
| --- | --- | --- | --- |
| Normal Linux SwiftPM build | Dynamic | glibc | System shared libraries |
| Swift Static Linux SDK build | Static | musl | Static archives built for that SDK and architecture |

There are no external Swift package dependencies. Foundation and Dispatch come from the Swift toolchain. Linux TLS uses the Zig bridge in `Native/Linux/openssl.zig` and the system OpenSSL ABI. A static executable necessarily includes linked OpenSSL archive code.

## Dynamic build

Install Zig 0.17.0 or newer and the distribution's OpenSSL development package. From the consuming package directory, run:

```sh
swift build -c release
```

`Scripts/validate-linux.sh debug` and `release` run the full Linux tests in Docker. See README for the validation image with curl, OpenSSL headers and make.

## Native Zig ABI

The automatic SwiftPM build-tool plugin compiles `Native/Linux/openssl.zig` against its explicit OpenSSL 3 declarations in `openssl_abi.zig`. SwiftPM assembles the generated output and links the selected system OpenSSL libraries. Zig owns no heap allocations. OpenSSL manages its own contexts, keys and memory BIOs.

Maintainers can verify the declarations against installed OpenSSL headers using:

```sh
python3 Scripts/validate-native-abi.py linux "$(uname -m)" -I /usr/include -I "/usr/include/$(uname -m)-linux-gnu"
```

## Static SDK and OpenSSL

Use a Static Linux SDK matching the compiler exactly. The validated configuration is Swift 6.4.2, aarch64, SDK `swift-6.4.2-RELEASE_static-linux-0.1.0`, and OpenSSL 3.5.9. Other architectures/toolchains require their own validation.

From the WebPortingKit repository root, build a dedicated image for the 6.4.2 SDK. The default Docker test runner uses a different Swift patch release.

```sh
docker build --build-arg SWIFT_VERSION=6.4.2 -f Scripts/LinuxValidation.Dockerfile \
  -t webportingkit-swift-validation:6.4.2-zig0.17 Scripts

docker run --rm \
  --mount type=volume,source=webportingkit-swift-sdks,target=/root/.swiftpm/swift-sdks \
  webportingkit-swift-validation:6.4.2-zig0.17 \
  swift sdk install \
  https://download.swift.org/swift-6.4.2-release/static-sdk/swift-6.4.2-RELEASE/swift-6.4.2-RELEASE_static-linux-0.1.0.artifactbundle.tar.gz \
  --checksum 3786b179936d9cc9e266dd506bd1654176358d7b25288e243359f4d17cc4dc5a

docker run --rm \
  --mount "type=bind,source=$PWD,target=/input,readonly" \
  --mount type=volume,source=webportingkit-musl-validation,target=/validation \
  --mount type=volume,source=webportingkit-swift-sdks,target=/root/.swiftpm/swift-sdks \
  -e WPK_MUSL_SYSROOT=/root/.swiftpm/swift-sdks/swift-6.4.2-RELEASE_static-linux-0.1.0.artifactbundle/swift-6.4.2-RELEASE_static-linux-0.1.0/swift-linux-musl/musl-1.2.5.sdk/aarch64 \
  webportingkit-swift-validation:6.4.2-zig0.17 bash /input/Scripts/build-musl-openssl.sh
```

The OpenSSL script verifies the cached or downloaded archive against the pinned [OpenSSL 3.5.9 release](https://github.com/openssl/openssl/releases/tag/openssl-3.5.9) SHA-256, extracts it into a clean build directory, compiles static libraries using the SDK's musl sysroot, and installs them in `/validation/openssl-musl`. It uses Linux kernel headers from the validation image without mixing glibc headers into musl compilation. Override `WPK_ARCH`, `WPK_MUSL_SYSROOT`, and `WPK_OPENSSL_PREFIX` for a different matched environment. When choosing a different release, set both `WPK_OPENSSL_VERSION` and its independently verified `WPK_OPENSSL_SHA256`.

A consumer build inside that environment uses:

```sh
swift build --swift-sdk aarch64-swift-linux-musl -c release \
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
    webportingkit-swift-validation:6.4.2-zig0.17 bash /input/Scripts/validate-linux-linking.sh "$mode"
done
```

The script builds `Tools/LinuxSmoke` as a separate consumer. For glibc it requires `libswiftCore.so` and `libc.so.6` in ELF dependencies. For musl it rejects any ELF interpreter or `NEEDED` shared-library entry. It then runs the executable and checks cleartext HTTP, OpenSSL HTTPS, HTTP/1.1 and HTTP/2 ALPN using curl. Source snapshots and build outputs stay in a dedicated Docker volume. Linking runs share a lock.

These checks verify executable linkage and interoperability on the tested architecture. They do not imply full HTTP conformance or validate every deployment environment.
