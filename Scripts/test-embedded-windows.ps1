# Exercise the real Unicode compiler and cache without modifying a user's cache.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$SwiftSource,
    [string]$ResourceDirectory
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'WindowsEmbeddedUnicode.ps1')
$target = switch ($env:VSCMD_ARG_TGT_ARCH) {
    'arm64' { 'aarch64-unknown-windows-msvc' }
    'x64' { 'x86_64-unknown-windows-msvc' }
    default { throw 'Run from a Visual Studio ARM64 or x64 developer shell.' }
}
$flags = @('-target', $target, '-enable-experimental-feature', 'Embedded', '-wmo', '-libc', 'MT')
if ($ResourceDirectory) { $flags += @('-resource-dir', $ResourceDirectory) }
$info = & swiftc @flags -print-target-info | ConvertFrom-Json
if ($LASTEXITCODE) { throw 'Cannot locate Swift toolchain.' }
$runtime = Join-Path $info.paths.runtimeResourcePath 'embedded'
if (Test-Path -LiteralPath (Join-Path $runtime "$target/WinEmbeddedSwiftConcurrency.lib")) {
    $runtime = Join-Path $runtime $target
}
$source = (Resolve-Path -LiteralPath $SwiftSource).Path
$settings = @{ Info = $info; Target = $target; Runtime = $runtime; WindowsSDK = $env:SDKROOT }

function Assert-Rejected([scriptblock]$Action, [string]$Expected) {
    try { & $Action | Out-Null }
    catch {
        if (!$_.Exception.Message.Contains($Expected)) { throw }
        return
    }
    throw "Expected rejection containing '$Expected'."
}

$original = $env:LOCALAPPDATA
$temporary = Join-Path ([IO.Path]::GetTempPath()) ("WPK test " + [guid]::NewGuid().ToString('N').Substring(0, 10))
$jobs = @()
try {
    $env:LOCALAPPDATA = [IO.Directory]::CreateDirectory($temporary).FullName
    Assert-Rejected { Get-WPKEmbeddedSupport @settings } '--prepare-embedded'
    $jobs = 1..2 | ForEach-Object {
        Start-Job -ArgumentList $PSScriptRoot, $settings, $source, $temporary -ScriptBlock {
            param($Scripts, $Settings, $Source, $Cache)
            $ErrorActionPreference = 'Stop'
            $env:LOCALAPPDATA = $Cache
            . (Join-Path $Scripts 'WindowsEmbeddedUnicode.ps1')
            (Get-WPKEmbeddedSupport @Settings -SwiftSource $Source).Library
        }
    }
    $paths = @($jobs | Receive-Job -Wait)
    if ($paths.Count -ne 2 -or $paths[0] -cne $paths[1]) { throw 'Concurrent preparation did not converge.' }
    $support = Get-WPKEmbeddedSupport @settings
    $library = $support.Library
    if (!(Test-Path -LiteralPath $support.SDK -PathType Container)) { throw 'Missing profile SDK.' }
    if ($library -cne $paths[0] -or !$library.StartsWith($temporary + '\')) { throw 'Unexpected cache entry.' }
    $timestamp = (Get-Item -LiteralPath $library).LastWriteTimeUtc
    $null = Get-WPKEmbeddedSupport @settings -SwiftSource $source
    if ((Get-Item -LiteralPath $library).LastWriteTimeUtc -ne $timestamp) { throw 'Cache hit rebuilt the archive.' }

    $wrong = $settings.Clone()
    $wrong.Target = 'incompatible'
    Assert-Rejected { Get-WPKEmbeddedSupport @wrong } 'SDK mismatch'
    $wrong = $settings.Clone()
    $wrong.Info = @{ compilerVersion = 'other'; target = $info.target }
    Assert-Rejected { Get-WPKEmbeddedSupport @wrong } 'SDK mismatch'
    $wrong = $settings.Clone()
    $wrong.WindowsSDK = $temporary
    Assert-Rejected { Get-WPKEmbeddedSupport @wrong } 'different Windows SDK'
    $cmake = [IO.Directory]::CreateDirectory((Join-Path $temporary 'cmake'))
    @('set(SWIFT_VERSION_MAJOR 0)', 'set(SWIFT_VERSION_MINOR 0)', 'set(SWIFT_VERSION_PATCHLEVEL 1)') |
        Set-Content -LiteralPath (Join-Path $cmake.FullName 'SwiftVersion.cmake')
    Assert-Rejected { Get-WPKEmbeddedSupport @settings -SwiftSource $temporary } 'Swift sources must match'

    $manifest = Join-Path (Split-Path $library -Parent) 'manifest.json'
    foreach ($file in $library, $manifest) {
        [IO.File]::WriteAllText($file, 'deliberately damaged test data')
        Assert-Rejected { Get-WPKEmbeddedSupport @settings } '--prepare-embedded'
        $null = Get-WPKEmbeddedSupport @settings -SwiftSource $source
        if ((Get-WPKEmbeddedSupport @settings).Library -cne $library) { throw 'Cache repair failed.' }
    }
    Write-Output "PASS: $target cache isolation, concurrent preparation, reuse, mismatch detection and repair"
} finally {
    $env:LOCALAPPDATA = $original
    if ($jobs) { $jobs | Remove-Job -Force }
    if ([IO.Directory]::Exists($temporary)) { [IO.Directory]::Delete($temporary, $true) }
}
