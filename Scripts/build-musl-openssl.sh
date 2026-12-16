#!/usr/bin/env bash
# Run inside the Linux validation container with the matching Static Linux SDK mounted.
set -euo pipefail
sdk_root="${WPK_MUSL_SYSROOT:?Set WPK_MUSL_SYSROOT to the SDK musl architecture directory}"
prefix="${WPK_OPENSSL_PREFIX:-/validation/openssl-musl}"
version="${WPK_OPENSSL_VERSION:-3.5.9}"
architecture="${WPK_ARCH:-aarch64}"
case "$architecture" in
    aarch64) openssl_target=linux-aarch64 ;;
    x86_64) openssl_target=linux-x86_64 ;;
    *) echo 'Unsupported architecture' >&2; exit 2 ;;
esac
mkdir -p /validation/openssl-build
cd /validation/openssl-build
archive="openssl-$version.tar.gz"
base="https://github.com/openssl/openssl/releases/download/openssl-$version"
if [[ ! -f "$archive" ]]; then curl -fL --retry 3 "$base/$archive" -o "$archive"; fi
curl -fL --retry 3 "$base/$archive.sha256" -o "$archive.sha256"
expected="$(awk '{print $1}' "$archive.sha256")"
printf '%s  %s\n' "$expected" "$archive" | sha256sum -c -
tar -xf "$archive"
cd "openssl-$version"
mkdir -p /validation/kernel-headers
cp -R /usr/include/linux /usr/include/asm-generic /validation/kernel-headers/
cp -R "/usr/include/$architecture-linux-gnu/asm" /validation/kernel-headers/
CC="clang -isystem /validation/kernel-headers --target=$architecture-unknown-linux-musl --sysroot=$sdk_root" AR=llvm-ar RANLIB=llvm-ranlib \
    ./Configure "$openssl_target" no-shared no-tests no-module no-dso --prefix="$prefix" --libdir=lib
make -j4 build_libs
make install_dev
