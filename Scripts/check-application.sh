#!/usr/bin/env bash
# Run the same black-box assertions on a standard or Embedded ApplicationSmoke binary.
set -euo pipefail
"$1" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true' EXIT
for ((attempt=0; attempt<100; attempt++)); do
    kill -0 "$pid"
    if (echo >/dev/tcp/127.0.0.1/18803) 2>/dev/null; then break; fi
    sleep 0.05
done

check() {
    local method=$1 path=$2 status=$3 expected=$4 payload=${5:-} line body
    exec 3<>/dev/tcp/127.0.0.1/18803
    printf '%s /%s HTTP/1.1\r\nHost: localhost\r\nCookie: theme=dark\r\nConnection: close\r\n%sContent-Length: %d\r\n\r\n%s' \
        "$method" "$path" "${7:-}" "${6:-${#payload}}" "$payload" >&3
    IFS= read -r -t 5 line <&3
    if [[ "$line" != "HTTP/1.1 $status "* ]]; then
        echo "$method /$path expected $status, received $line" >&2
        exit 1
    fi
    while IFS= read -r -t 5 line <&3; do [[ "$line" == $'\r' ]] && break; done
    body=$(cat <&3)
    exec 3>&-
    if [[ "$body" != "$expected" ]]; then
        echo "$method /$path unexpected body: $body" >&2
        exit 1
    fi
    echo "$method /$path $status"
}
check GET health 200 '{"status":"ok"}'
check GET 'api/%74est?query=one' 200 '{"path":"test"}'
check GET 'api/%FF' 400 ''
check GET api/EXACT 204 ''
check GET api/test 200 '{"path":"test"}'
check GET cookie 200 '{"theme":"dark"}'
check GET missing 404 missing
check POST echo 201 payload payload
check POST echo 413 '' '' 4097
check POST echo 413 '' "$(printf '%04097d' 0)"
check PUT state 202 ''
check DELETE state 204 ''
check POST events/id 200 '{"accepted":true}'
check PUT events/id 202 ''
check DELETE events/id 204 ''
check GET cached 304 '' '' 0 $'If-None-Match: "v1"\r\n'
check GET redirect 302 ''
check POST form 200 '{"name":"A+B C"}' 'name=A%2BB+C'

check GET raw 200 shared
check POST raw-endpoint 200 payload payload
check GET resource 200 asset
check GET stamp 200 stamp
check GET stamp 304 '' '' 0 $'If-Modified-Since: Tue, 14 Nov 2023 22:13:20 GMT\r\n'
check POST parts 200 value $'--w\r\nContent-Disposition: form-data; name="f"\r\n\r\nvalue\r\n--w--\r\n' '' $'Content-Type: multipart/form-data; boundary=w\r\n'

# Stalled clients must expire while an unrelated application request succeeds.
exec 4<>/dev/tcp/127.0.0.1/18803
exec 5<>/dev/tcp/127.0.0.1/18803
exec 6<>/dev/tcp/127.0.0.1/18803
printf 'GET /health HTTP/1.1\r\nHo' >&4
printf 'POST /echo HTTP/1.1\r\nHost: localhost\r\nContent-Length: 20\r\n\r\na' >&5
printf 'GET /wait HTTP/1.1\r\nHost: localhost\r\n\r\n' >&6
check GET health 200 '{"status":"ok"}'
for fd in 4 5 6; do
    result=0
    IFS= read -r -t 5 line <&"$fd" || result=$?
    if [[ "$result" != 1 || -n "$line" ]]; then
        echo "Expected EOF on stalled connection $fd, got $result $line" >&2
        exit 1
    fi
done
exec 4>&- 5>&- 6>&-
echo 'Header, upload and handler deadlines passed'
check GET health 200 '{"status":"ok"}'
