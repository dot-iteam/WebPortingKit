#!/usr/bin/env bash
# Coverage-guided parser fuzzing; no dependency is added to the framework package.
set -euo pipefail
package_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
output="${WPK_FUZZ_OUTPUT:-/tmp/wpk-protocol-fuzz}"
mkdir -p "$output/corpus" "$output/artifacts"
cd "$package_directory"
sources=(Sources/WebPortingKit/HTTP/HTTP2/HPACK/*.swift)
for name in HTTPBody HTTPHeaders HTTPMethod HTTPRequestHead HTTPVersion HTTPToken; do
    sources+=("Sources/WebPortingKit/HTTP/Values/$name.swift")
done
sources+=(Sources/WebPortingKit/HTTP/HTTP1/HTTP1ConnectionOption.swift
          Sources/WebPortingKit/HTTP/HTTP1/HTTP1RequestDecoder.swift
          Sources/WebPortingKit/HTTP/HTTP1/HTTP1RequestTarget.swift
          Sources/WebPortingKit/HTTP/Values/PercentDecoding.swift
          Sources/WebPortingKit/Routing/RequestPath.swift
          Sources/WebPortingKit/HTTP/HTTP2/HTTP2Frame.swift
          Sources/WebPortingKit/HTTP/HTTP2/HTTP2RequestFields.swift)
swiftc -g -O -sanitize=fuzzer,address -parse-as-library "${sources[@]}" \
    Tools/ProtocolFuzz/ProtocolFuzz.swift -o "$output/protocol-fuzz"
printf 'GET / HTTP/1.1\r\nHost: example.com\r\n\r\n' > "$output/corpus/get"
printf 'POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n0\r\n\r\n' > "$output/corpus/chunked"
printf '\202\207\204\001\001a' > "$output/corpus/hpack"
"$output/protocol-fuzz" "$output/corpus" -artifact_prefix="$output/artifacts/" \
    -max_len=65536 -timeout=5 -rss_limit_mb=2048 -seed=5722187 \
    -max_total_time="${WPK_FUZZ_SECONDS:-120}" "$@"
