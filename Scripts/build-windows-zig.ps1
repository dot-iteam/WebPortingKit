# Build the Windows C-ABI archive in a Visual Studio developer shell.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$Directory,
    [switch]$Embedded,
    [switch]$RunTests,
    [string]$Zig = 'zig.exe'
)

$ErrorActionPreference = 'Stop'
switch ($env:VSCMD_ARG_TGT_ARCH) {
    'x64' { $target = 'x86_64-windows-msvc' }
    'arm64' { $target = 'aarch64-windows-msvc' }
    default { throw 'Use a Visual Studio developer shell targeting x64 or ARM64.' }
}
$version = & $Zig version
if ($LASTEXITCODE -or ([version]($version.Trim().Split('-')[0]) -lt [version]'0.17.0')) {
    throw 'Use Zig 0.17.0 or newer for the Windows backend.'
}
$source = Join-Path (Split-Path $PSScriptRoot -Parent) 'Native/Windows'
$modules = if ($Embedded) { @('sockets') } else { @('sockets', 'tls', 'files') }
$destination = Join-Path ($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Directory)) $target
New-Item -ItemType Directory -Path $destination -Force | Out-Null

# Stage the objects and archive privately. A failed or concurrent build cannot
# leave a partial archive at the path observed by the Swift linker.
$stage = Join-Path $destination ([Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage | Out-Null
try {
    $sdk = Join-Path $stage 'sdk.zig'
    # Stream the generated module directly to disk without PowerShell text conversion.
    # Translate Zig's bundled Win32 declarations for consistent SDK coverage.
    # The objects and tests still target the Visual Studio ABI.
    $headerTarget = $target.Replace('-msvc', '-gnu')
    $header = Join-Path $source 'sdk.h'
    $translation = Start-Process -FilePath $Zig -ArgumentList "translate-c -target $headerTarget -lc `"$header`"" `
        -RedirectStandardOutput $sdk -Wait -NoNewWindow -PassThru
    if ($translation.ExitCode) { throw 'Windows SDK translation failed.' }
    if ($RunTests) {
        foreach ($module in @('sockets', 'files', 'tls')) {
            & $Zig test -target $target -lc -O ReleaseSafe -fllvm --dep sdk "-Mroot=$source/$module.zig" "-Msdk=$sdk" `
                -lkernel32 -lntdll -lws2_32 -lsecur32 -lcrypt32 -lncrypt -lbcrypt | Out-Host
            if ($LASTEXITCODE) { throw "Zig tests failed for $module." }
        }
    }
    $objects = @(foreach ($module in $modules) {
        $name = "$module.obj"
        $object = Join-Path $stage $name
        & $Zig build-obj -target $target -lc -O ReleaseSafe -fllvm --dep sdk "-Mroot=$source/$module.zig" "-Msdk=$sdk" "-femit-bin=$object" | Out-Host
        if ($LASTEXITCODE) { throw "Zig failed to build $module." }
        $name
    })
    $filename = if ($Embedded) { 'WPKWindowsEmbedded.lib' } else { 'WPKWindowsZig.lib' }
    $archive = Join-Path $stage $filename
    Push-Location -LiteralPath $stage
    try {
        & lib.exe /nologo /Brepro "/out:$filename" @objects | Out-Host
        if ($LASTEXITCODE) { throw 'Could not create the Zig backend archive.' }
    } finally {
        Pop-Location
    }

    # SwiftPM tracks linker arguments, so a changed archive needs a new path.
    $digest = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    $output = Join-Path $destination "$([System.IO.Path]::GetFileNameWithoutExtension($filename))-$digest.lib"
    try {
        [System.IO.File]::Move($archive, $output)
    } catch [System.IO.IOException] {
        if (!(Test-Path -LiteralPath $output -PathType Leaf)) { throw }
    }
    Write-Output $output
} finally {
    Remove-Item -LiteralPath $stage -Recurse -Force
}
