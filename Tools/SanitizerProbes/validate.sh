#!/usr/bin/env bash
# Run inside the pinned Linux validation image. No WPK source is linked into these probes.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
output="${WPK_PROBE_OUTPUT:-/tmp/wpk-sanitizer-probes}"
mkdir -p "$output"
swift --version
for name in ReleasedWeak LiveObject URLSession Cycle; do
    flags=()
    if [[ "$name" == URLSession ]]; then flags+=(-parse-as-library); fi
    swiftc -g -sanitize=address "${flags[@]}" "$root/Tools/SanitizerProbes/$name.swift" -o "$output/$name" > "$output/$name-build.log" 2>&1
    for mode in raw baseline; do
        options=''
        if [[ "$mode" == baseline ]]; then options="suppressions=$root/Scripts/lsan-swift-6.4.2.supp:print_suppressions=1"; fi
        status=0
        ASAN_OPTIONS=detect_leaks=1 LSAN_OPTIONS="$options" "$output/$name" > "$output/$name-$mode.log" 2>&1 || status=$?
        printf '%s %s exit=%s\n' "$name" "$mode" "$status"
        if [[ "$name" == Cycle || ( "$mode" == raw && "$name" != ReleasedWeak ) ]]; then
            [[ "$status" != 0 ]]
            grep -q 'ERROR: LeakSanitizer' "$output/$name-$mode.log"
        else
            [[ "$status" == 0 ]]
        fi
    done
done
zig build-obj -OReleaseSafe -fllvm -fPIC -lc --cache-dir "$output/zig-cache" \
    --global-cache-dir "$output/zig-global-cache" "-femit-bin=$output/curl-control.o" \
    "$root/Tools/SanitizerProbes/Curl.zig" > "$output/curl-build.log" 2>&1
clang -g -fsanitize=address "$output/curl-control.o" -lcurl -o "$output/curl-control" >> "$output/curl-build.log" 2>&1
ASAN_OPTIONS=detect_leaks=1 "$output/curl-control" > "$output/curl-control.log" 2>&1
printf 'curl control exit=0\n'
