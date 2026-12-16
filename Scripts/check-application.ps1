# Run against an ApplicationSmoke server on Windows.
$ErrorActionPreference = 'Stop'
function Test-Route($Method, $Path, $Status, $Expected, $Body = '') {
    $options = @('-sS', '--max-time', '5', '-X', $Method, '-H', 'Cookie: theme=dark',
                 '-H', 'If-None-Match: \"v1\"', '-w', '%{http_code}')
    if ($Body) { $options += @('--data-binary', $Body) }
    $result = & curl.exe @options "http://127.0.0.1:18803/$Path"
    if ($LASTEXITCODE -or $result -cne "$Expected$Status") {
        throw "$Method /$Path returned $result, expected $Expected$Status"
    }
    Write-Output "$Method /$Path $Status"
}
Test-Route GET health 200 '{"status":"ok"}'
Test-Route GET 'api/%74est?query=one' 200 '{"path":"test"}'
Test-Route GET 'api/%FF' 400 ''
Test-Route GET api/EXACT 204 ''
Test-Route GET api/test 200 '{"path":"test"}'
Test-Route GET cookie 200 '{"theme":"dark"}'
Test-Route GET missing 404 missing
Test-Route POST echo 201 payload payload
Test-Route POST echo 413 '' ('x' * 4097)
Test-Route PUT state 202 ''
Test-Route DELETE state 204 ''
Test-Route POST events/id 200 '{"accepted":true}'
Test-Route PUT events/id 202 ''
Test-Route DELETE events/id 204 ''
Test-Route GET cached 304 ''
Test-Route GET redirect 302 ''
Test-Route POST form 200 '{"name":"A+B C"}' 'name=A%2BB+C'

$clients = @()
try {
    foreach ($request in @(
        "GET /health HTTP/1.1`r`nHo",
        "POST /echo HTTP/1.1`r`nHost: localhost`r`nContent-Length: 20`r`n`r`na",
        "GET /wait HTTP/1.1`r`nHost: localhost`r`n`r`n"
    )) {
        $client = [Net.Sockets.TcpClient]::new('127.0.0.1', 18803)
        $clients += $client
        $client.ReceiveTimeout = 5000
        $bytes = [Text.Encoding]::ASCII.GetBytes($request)
        $client.GetStream().Write($bytes, 0, $bytes.Length)
    }
    Test-Route GET health 200 '{"status":"ok"}'
    foreach ($client in $clients) {
        try {
            if ($client.GetStream().ReadByte() -ne -1) { throw 'Unexpected response after deadline' }
        } catch {
            if ($_.Exception.GetBaseException().SocketErrorCode -ne 'ConnectionReset') { throw }
        }
    }
    Write-Output 'Header, upload and handler deadlines passed'
} finally {
    foreach ($client in $clients) { $client.Dispose() }
}
Test-Route GET health 200 '{"status":"ok"}'
