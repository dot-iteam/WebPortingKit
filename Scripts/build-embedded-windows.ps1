# Run from the consuming project in a Visual Studio developer PowerShell.
[CmdletBinding()]
param(
    [string[]]$Source,
    [string]$SourceList,
    [string]$NativeArchive,
    [switch]$PrepareOnly,
    [string]$SwiftSource,
    [string]$Output = '.build/embedded-windows/App.exe',
    [string]$ResourceDirectory,
    [string]$WindowsSDK,
    [string]$Zig = 'zig.exe',
    [ValidateSet('debug', 'release')]
    [string]$Configuration = 'release'
)

$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT' -or !$env:VSCMD_ARG_TGT_ARCH) {
    throw 'Use a Windows Visual Studio developer PowerShell targeting x64 or ARM64.'
}
switch ($env:VSCMD_ARG_TGT_ARCH) {
    'x64' { $target = 'x86_64-unknown-windows-msvc' }
    'arm64' { $target = 'aarch64-unknown-windows-msvc' }
    default { throw "Unsupported Visual Studio target $($env:VSCMD_ARG_TGT_ARCH)" }
}

$package = Split-Path $PSScriptRoot -Parent
if ($PrepareOnly -and (!$SwiftSource -or $Source -or $SourceList -or $NativeArchive)) {
    throw 'PrepareOnly requires SwiftSource and no application inputs.'
}
. (Join-Path $PSScriptRoot 'WindowsEmbeddedUnicode.ps1')

$compilerFlags = @('-target', $target, '-enable-experimental-feature', 'Embedded', '-wmo', '-libc', 'MT')
if ($ResourceDirectory) { $compilerFlags += @('-resource-dir', (Resolve-Path -LiteralPath $ResourceDirectory).Path) }
if (!$WindowsSDK) { $WindowsSDK = $env:SDKROOT }
if ($WindowsSDK) {
    $WindowsSDK = (Resolve-Path -LiteralPath $WindowsSDK).Path
    $compilerFlags += @('-sdk', $WindowsSDK)
}
$info = & swiftc @compilerFlags -print-target-info | ConvertFrom-Json
if ($LASTEXITCODE -or !$info.paths.runtimeResourcePath) { throw 'Swift could not resolve the resource directory.' }

$runtime = Join-Path $info.paths.runtimeResourcePath 'embedded'
$targetRuntime = Join-Path $runtime $target
if (Test-Path (Join-Path $targetRuntime 'WinEmbeddedSwiftConcurrency.lib')) { $runtime = $targetRuntime }
$shims = Join-Path $runtime 'InternalShims'
$platform = Join-Path $runtime 'WinEmbeddedSwiftPlatform.lib'
$concurrency = Join-Path $runtime 'WinEmbeddedSwiftConcurrency.lib'
foreach ($entry in $platform, $concurrency, $shims) {
    if (!(Test-Path -LiteralPath $entry)) {
        throw "Missing $entry. Provision the matching win-embedded-swift SDK with setup --concurrency."
    }
}

$support = Get-WPKEmbeddedSupport -Info $info -Target $target -Runtime $runtime `
    -WindowsSDK $WindowsSDK -SwiftSource $SwiftSource
$unicodeLibrary = $support.Library
Write-Output "WPK_UNICODE_ARCHIVE=$unicodeLibrary"
if ($PrepareOnly) { return }
# Use the profile's exact SDK even if the developer shell did not set SDKROOT.
if (!$WindowsSDK) { $compilerFlags += @('-sdk', $support.SDK) }

if ($SourceList) {
    if ($Source) { throw 'Specify Source or SourceList.' }
    $Source = @(Get-Content -LiteralPath $SourceList -Encoding UTF8)
}
if (!$Source) { throw 'Specify at least one Swift source.' }
$consumerSources = @($Source | ForEach-Object { (Resolve-Path -LiteralPath $_).Path })
$outputFile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
$work = Split-Path $outputFile -Parent
$interop = Join-Path $package 'Sources/CWPKWindows'

New-Item -ItemType Directory -Path $work -Force | Out-Null
$archive = if ($NativeArchive) { (Resolve-Path -LiteralPath $NativeArchive).Path }
else { & (Join-Path $PSScriptRoot 'build-windows-zig.ps1') -Directory $work -Embedded -Zig $Zig }

# Compile in one module on Windows so COFF codegen can see the concrete
# witnesses and error types. The importing source also builds with regular SwiftPM.
Push-Location -LiteralPath $package
try {
    $librarySources = @(Get-ChildItem Sources/WebPortingKit -Recurse -Filter '*.swift' |
        ForEach-Object { Resolve-Path -LiteralPath $_.FullName -Relative })
    $optimization = @(if ($Configuration -eq 'debug') { '-Onone'; '-g' } else { '-Osize' })
    & swiftc @compilerFlags -module-name WebPortingKit -parse-as-library -I $interop -I $shims @optimization -use-ld=link -nostartfiles `
        @librarySources @consumerSources $archive $unicodeLibrary $platform $concurrency -Xlinker mincore.lib -Xlinker ws2_32.lib -o $outputFile
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
