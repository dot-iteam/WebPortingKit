#!/usr/bin/env bash
# Run in Linux x86_64 with an already built smoke executable and curl HTTP/2 support.
set -euo pipefail
package_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
output="${WPK_CONFORMANCE_OUTPUT:-/tmp/wpk-conformance}"
mkdir -p "$output"
if [[ ! -x "$output/h2spec" ]]; then
    curl -fsSL --retry 3 https://github.com/summerwind/h2spec/releases/download/v2.6.0/h2spec_linux_amd64.tar.gz -o "$output/h2spec.tar.gz"
    printf '%s  %s\n' 157ee0de702e01ad40e752dbf074b366027e550c8e7504f9450da2809e279318 "$output/h2spec.tar.gz" | sha256sum -c -
    tar -C "$output" -xf "$output/h2spec.tar.gz"
fi
"${1:?Pass the LinuxSmoke executable}" 18763 \
    "$package_directory/Tests/WebPortingKitTest/Fixtures/sample-key.pem" \
    "$package_directory/Tests/WebPortingKitTest/Fixtures/sample.pem" > "$output/server.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true' EXIT
ready=0
for _ in $(seq 1 100); do
    if curl -kfsS --noproxy '*' --max-time 2 https://127.0.0.1:18763/ping > /dev/null 2>&1; then ready=1; break; fi
    kill -0 "$pid"
    sleep 0.1
done
[[ "$ready" == 1 ]]
status=0
"$output/h2spec" -t -k -S -p 18763 -P /ping -j "$output/result.xml" > "$output/h2spec.log" 2>&1 || status=$?
cat "$output/h2spec.log"
[[ "$status" == 0 ]] || exit "$status"
python3 "$package_directory/Scripts/h2spec-report.py" "$output/result.xml"
