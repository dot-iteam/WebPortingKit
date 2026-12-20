#!/usr/bin/env bash
# SwiftPM build-tool command. All generated files stay in the plugin work directory.
set -euo pipefail
zig="$1"
platform="$2"
source="$3"
output="$4"
work="$(dirname "$output")"
if ! command -v "$zig" >/dev/null 2>&1; then
    echo "WebPortingKit requires Zig 0.17.0 or newer on PATH" >&2
    exit 1
fi
version="$("$zig" version)"
if [[ ! "$version" =~ ^([0-9]+)\.([0-9]+)\.[0-9]+(-[^[:space:]]+)?$ ]]; then
    echo "Unrecognized Zig version: $version" >&2
    exit 1
fi
if (( 10#${BASH_REMATCH[1]} == 0 && 10#${BASH_REMATCH[2]} < 17 )); then
    echo "Zig 0.17.0 or newer is required (found $version)" >&2
    exit 1
fi

case "$platform" in
    Linux) target=linux-gnu; entry=openssl.zig; flags=(-fPIC) ;;
    Windows) target=windows-msvc; entry=root.zig; flags=() ;;
    *) echo "Unsupported platform: $platform" >&2; exit 1 ;;
esac

stage="$(mktemp -d "$work/native.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
{
    echo '// Generated from the WebPortingKit Zig sources.'
    if [[ "$platform" == Linux ]]; then echo '#if defined(__linux__)'; else echo '#if defined(_WIN32)'; fi
    for arch in aarch64 x86_64; do
        "$zig" build-obj -target "$arch-$target" -OReleaseSafe -fllvm -fstrip -fno-emit-bin \
            "-femit-asm=$stage/$arch.s" --cache-dir "$work/zig-cache" \
            --global-cache-dir "$work/zig-global-cache" "${flags[@]}" "$source/$entry"
        if [[ "$arch" == aarch64 ]]; then
            echo '#if defined(__aarch64__) || defined(_M_ARM64)'
        else
            echo '#elif defined(__x86_64__) || defined(_M_X64)'
        fi
        cat "$stage/$arch.s"
        echo
    done
    echo '#else'
    echo '#error Unsupported WebPortingKit native architecture'
    echo '#endif'
    echo '#endif'
} > "$stage/WebPortingKit.S"
mv "$stage/WebPortingKit.S" "$output"
