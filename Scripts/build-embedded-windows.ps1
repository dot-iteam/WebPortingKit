# Run from the consuming project in a Visual Studio developer PowerShell.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string[]]$Source,
    [Parameter(Mandatory)]
    [string]$SwiftSource,
    [string]$Output = '.build/embedded-windows/App.exe',
    [string]$ResourceDirectory,
    [string]$WindowsSDK,
    [string]$Zig = 'zig.exe'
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
$SwiftSource = (Resolve-Path -LiteralPath $SwiftSource).Path
$consumerSources = @($Source | ForEach-Object { (Resolve-Path -LiteralPath $_).Path })
$outputFile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
$work = Join-Path (Split-Path $outputFile -Parent) 'WebPortingKit-build'
$interop = Join-Path $package 'Sources/CWPKWindows'

$compilerFlags = @('-target', $target, '-enable-experimental-feature', 'Embedded', '-wmo', '-libc', 'MT')
if ($ResourceDirectory) { $compilerFlags += @('-resource-dir', (Resolve-Path -LiteralPath $ResourceDirectory).Path) }
if ($WindowsSDK) { $compilerFlags += @('-sdk', (Resolve-Path -LiteralPath $WindowsSDK).Path) }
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

New-Item -ItemType Directory -Path $work -Force | Out-Null
$archive = & (Join-Path $PSScriptRoot 'build-windows-zig.ps1') -Directory $work -Embedded -Zig $Zig

# The 6.4.2 Windows concurrency profile supplies normalization and hashing.
# Build the remaining Unicode tables from the same Swift release for String operations.
$unicode = Join-Path $SwiftSource 'stdlib/public/stubs/Unicode'
$unicodeFlags = @(
    '-target', $target, '-std=c++17', '-O2', '-fms-runtime-lib=static',
    '-DSWIFT_STATIC_STDLIB', '-DSWIFT_STDLIB_ENABLE_UNICODE_DATA=1',
    '-I', $unicode, '-I', (Join-Path $SwiftSource 'stdlib/public/SwiftShims')
)
$unicodeObjects = @()
foreach ($table in @(
    @{ Name = 'UnicodeGrapheme'; Symbols = @('getGraphemeBreakProperty', 'isInCB_Consonant') },
    @{ Name = 'UnicodeEmoji'; Symbols = @('isExtendedPictographic') },
    @{ Name = 'UnicodeScalarProps'; Symbols = @('getMapping', 'getSpecialMapping') }
)) {
    $name = $table.Name
    $sourceFile = Join-Path $work "$name.cpp"
    $nativeObject = Join-Path $work "$name.obj"
    $content = Get-Content -LiteralPath (Join-Path $unicode "$name.cpp") -Raw
    # The Windows Swift module imports these function pointers from a DLL.
    # Point them at the corresponding statically linked implementation.
    foreach ($symbol in $table.Symbols) {
        $function = "_swift_stdlib_$symbol"
        $content += "`nextern `"C`" decltype(&$function) const __imp_$function = &$function;`n"
    }
    [System.IO.File]::WriteAllText($sourceFile, $content)
    & clang++.exe @unicodeFlags -c $sourceFile -o $nativeObject
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    $unicodeObjects += $nativeObject
}

# Compile in one module on Windows so COFF codegen can see the concrete
# witnesses and error types. The importing source also builds with regular SwiftPM.
Push-Location -LiteralPath $package
try {
    $librarySources = @(Get-ChildItem Sources/WebPortingKit -Recurse -Filter '*.swift' |
        ForEach-Object { Resolve-Path -LiteralPath $_.FullName -Relative })
    & swiftc @compilerFlags -module-name WebPortingKit -parse-as-library -I $interop -I $shims -Osize -use-ld=link -nostartfiles `
        @librarySources @consumerSources $archive @unicodeObjects $platform $concurrency -Xlinker mincore.lib -Xlinker ws2_32.lib -o $outputFile
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
