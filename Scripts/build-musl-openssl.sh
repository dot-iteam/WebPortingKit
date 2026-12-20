#!/usr/bin/env bash
# Run inside the Linux validation container with the matching Static Linux SDK mounted.
set -euo pipefail
sdk_root="${WPK_MUSL_SYSROOT:?Set WPK_MUSL_SYSROOT to the SDK musl architecture directory}"
prefix="${WPK_OPENSSL_PREFIX:-/validation/openssl-musl}"
version="${WPK_OPENSSL_VERSION:-3.5.9}"
architecture="${WPK_ARCH:-aarch64}"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo 'Expected a numeric OpenSSL release version (major.minor.patch)' >&2
    exit 2
fi
# https://github.com/openssl/openssl/releases/tag/openssl-3.5.9
if [[ "$version" == 3.5.9 ]]; then
    expected=603f5602e2eef00d77fbd429d34dcd5822bb301757a1bc9cdb24c670f1eb859a
else
    expected="${WPK_OPENSSL_SHA256:?Set WPK_OPENSSL_SHA256 for a custom OpenSSL release}"
fi
if [[ ! "$expected" =~ ^[[:xdigit:]]{64}$ ]]; then
    echo 'Expected a 64-digit SHA-256 checksum' >&2
    exit 2
fi
case "$architecture" in
    aarch64) openssl_target=linux-aarch64 ;;
    x86_64) openssl_target=linux-x86_64 ;;
    *) echo 'Unsupported architecture' >&2; exit 2 ;;
esac
cache=/validation/openssl-build
mkdir -p "$cache"
exec 9>"$cache/build.lock"
flock 9
work="$(mktemp -d "$cache/work.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
archive="openssl-$version.tar.gz"
if [[ ! -f "$cache/$archive" ]]; then
    curl --proto '=https' --proto-redir '=https' -fL --retry 3 \
        "https://github.com/openssl/openssl/releases/download/openssl-$version/$archive" -o "$work/$archive"
    printf '%s  %s\n' "$expected" "$work/$archive" | sha256sum -c -
    mv "$work/$archive" "$cache/$archive"
else
    printf '%s  %s\n' "$expected" "$cache/$archive" | sha256sum -c -
fi
# A verified tarball must never be overlaid onto an old, modified source tree.
tar -xf "$cache/$archive" -C "$work"
cd "$work/openssl-$version"
mkdir "$work/kernel-headers"
cp -R /usr/include/linux /usr/include/asm-generic "$work/kernel-headers/"
cp -R "/usr/include/$architecture-linux-gnu/asm" "$work/kernel-headers/"
CC="clang -isystem $work/kernel-headers --target=$architecture-unknown-linux-musl --sysroot=$sdk_root" AR=llvm-ar RANLIB=llvm-ranlib \
    ./Configure "$openssl_target" no-shared no-tests no-module no-dso --prefix="$prefix" --libdir=lib
make -j4 build_libs
make install_dev
