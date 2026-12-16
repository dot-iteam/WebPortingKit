# Run from the package being built in a Visual Studio developer shell.
[CmdletBinding()]
param(
    [ValidateSet('build', 'test')]
    [string]$Command = 'build',
    [string[]]$SwiftArguments = @(),
    [string]$Zig = 'zig.exe'
)

$ErrorActionPreference = 'Stop'
$archive = & (Join-Path $PSScriptRoot 'build-windows-zig.ps1') -Directory '.build/wpk-windows-zig' `
    -Zig $Zig -RunTests:($Command -eq 'test')
& swift $Command --build-system native -Xlinker $archive @SwiftArguments
exit $LASTEXITCODE
