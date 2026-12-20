#!/usr/bin/env bash
# Runs inside the validation container; source is copied to its dedicated volume.
set -euo pipefail
exec 9>/validation/linking.lock
flock 9
mode="${1:-musl}"
case "$mode" in glibc|musl) ;; *) echo 'Usage: validate-linux-linking.sh [glibc|musl]' >&2; exit 2 ;; esac
source_directory="${WPK_LINKING_SOURCE:-/validation/linking-source/WebPortingKit}"
if [[ -z "${WPK_LINKING_SOURCE:-}" ]]; then
    rm -rf "$source_directory"
    mkdir -p "$source_directory"
    # Exclude caches at every depth, including a consumer's local build directory.
    tar -C /input --exclude=.build --exclude=.git --exclude=.swiftpm -cf - . | tar -C "$source_directory" -xf -
fi
cd "$source_directory/Tools/LinuxSmoke"
flags=(--scratch-path "/validation/linking-$mode" --configuration release --jobs 4)
if [[ "$mode" == musl ]]; then
    sdk="${WPK_SWIFT_SDK:-aarch64-swift-linux-musl}"
    prefix="${WPK_OPENSSL_PREFIX:-/validation/openssl-musl}"
    flags+=(--swift-sdk "$sdk" -Xlinker "-L$prefix/lib")
fi
swift build "${flags[@]}" --product LinuxSmoke
bin="$(swift build "${flags[@]}" --show-bin-path)/LinuxSmoke"
dynamic="$(readelf -d "$bin")"
printf '%s\n' "$dynamic"
if [[ "$mode" == musl ]]; then
    headers="$(readelf -l "$bin")"
    if [[ "$headers" == *INTERP* || "$dynamic" == *NEEDED* ]]; then
        echo 'Expected a fully static musl executable' >&2; exit 1
    fi
else
    grep -F '[libswiftCore.so]' <<<"$dynamic"
    grep -F '[libc.so.6]' <<<"$dynamic"
fi
pid=''
trap 'if [[ -n "$pid" ]]; then kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi' EXIT
probe() {
    local url="$1"
    local response=''
    for _ in $(seq 1 100); do
        if response="$(curl -kfsS --noproxy '*' --max-time 2 "$url" 2>/dev/null)"; then
            [[ "$response" == wpk-linux-ok ]]
            return
        fi
        kill -0 "$pid"
        sleep 0.1
    done
    echo "Server did not respond: $url" >&2; return 1
}
"$bin" 18761 & pid=$!
probe http://127.0.0.1:18761/ping
kill "$pid"; wait "$pid" || true; pid=''
"$bin" 18762 "$source_directory/Tests/WebPortingKitTest/Fixtures/sample-key.pem" "$source_directory/Tests/WebPortingKitTest/Fixtures/sample.pem" & pid=$!
probe https://127.0.0.1:18762/ping
[[ "$(curl -kfsS --noproxy '*' --http2 --max-time 5 -o /dev/null -w '%{http_version}' https://127.0.0.1:18762/ping)" == 2 ]]
[[ "$(curl -kfsS --noproxy '*' --http1.1 --max-time 5 -o /dev/null -w '%{http_version}' https://127.0.0.1:18762/ping)" == 1.1 ]]
echo "PASS: $mode linking, HTTP, system OpenSSL HTTPS, HTTP/2 and ALPN"
