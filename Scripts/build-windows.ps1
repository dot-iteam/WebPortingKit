# Run from the package being built in a Visual Studio developer shell.
[CmdletBinding()]
param(
    [ValidateSet('build', 'test')]
    [string]$Command = 'build',
    [string[]]$SwiftArguments = @(),
    [switch]$UseNativeBuildSystem,
    [string]$Zig = 'zig.exe'
)

$ErrorActionPreference = 'Stop'
$zigPath = (Get-Command $Zig -ErrorAction Stop).Source
$env:PATH = "$(Split-Path $zigPath -Parent);$env:PATH"
if ($Command -eq 'test') {
    & (Join-Path $PSScriptRoot 'build-windows-zig.ps1') -Directory '.build/wpk-windows-zig' `
        -Zig $zigPath -RunTests | Out-Null
}
$flags = @()
if ($UseNativeBuildSystem) {
    $flags += @('--build-system', 'native')
} elseif ($env:VCToolsInstallDir -and $env:VSCMD_ARG_TGT_ARCH) {
    # Swift Build can select a newer VS product without C++ tools.
    $tools = $env:VCToolsInstallDir.TrimEnd('\')
    $libs = Join-Path $tools "lib/$env:VSCMD_ARG_TGT_ARCH"
    $flags += @('-Xswiftc', '-visualc-tools-root', '-Xswiftc', $tools, '-Xlinker', "/LIBPATH:$libs")
    if ($env:WindowsSdkDir -and $env:WindowsSDKVersion) {
        $flags += @('-Xswiftc', '-windows-sdk-root', '-Xswiftc', $env:WindowsSdkDir.TrimEnd('\'),
                    '-Xswiftc', '-windows-sdk-version', '-Xswiftc', $env:WindowsSDKVersion.TrimEnd('\'))
    }
}

# Swift Build can import Testing in a subprocess that loses the developer
# shell's MSVC search paths. Compile the SDK interfaces in this shell instead.
# Keep these modules private to the test invocation and leave the SDK intact.
$modules = $null
try {
    if ($Command -eq 'test' -and !$UseNativeBuildSystem -and $env:SDKROOT -and $env:VCToolsInstallDir) {
        $info = & swiftc -print-target-info | ConvertFrom-Json
        if ($LASTEXITCODE) { throw 'Cannot locate the active Swift toolchain.' }
        $sdk = $env:SDKROOT.TrimEnd('\')
        $developer = Split-Path (Split-Path $sdk -Parent) -Parent
        $version = $info.swiftCompilerTag -replace '^swift-|-RELEASE$', ''
        $triple = $info.target.triple
        $testing = Join-Path $developer "Library/Testing-$version/usr/lib/swift/windows"
        if (Test-Path -LiteralPath "$testing/Testing.swiftmodule/$triple.swiftinterface") {
            $modules = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
            [IO.Directory]::CreateDirectory($modules) | Out-Null
            foreach ($name in 'Testing', '_Testing_Foundation', '_Testing_WinSDK') {
                $interface = "$testing/$name.swiftmodule/$triple.swiftinterface"
                if (!(Test-Path -LiteralPath $interface)) { continue }
                & swiftc -frontend -compile-module-from-interface $interface -module-name $name `
                    -target $triple -sdk $sdk -I $testing -I $modules -o "$modules/$name.swiftmodule"
                if ($LASTEXITCODE) { throw "Could not compile $name from $interface." }
            }
            $flags += @('-Xswiftc', '-I', '-Xswiftc', $modules)
        }
    }
    & swift $Command @flags @SwiftArguments
    exit $LASTEXITCODE
} finally {
    if ($modules -and [IO.Directory]::Exists($modules)) { [IO.Directory]::Delete($modules, $true) }
}
