# Compatibility entry point for the SwiftPM native archive plugin.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$Directory,
    [switch]$Embedded,
    [switch]$RunTests,
    [string]$Zig = 'zig.exe'
)
$ErrorActionPreference = 'Stop'
$package = Split-Path $PSScriptRoot -Parent
$scratch = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Directory)
$zigPath = (Get-Command $Zig -ErrorAction Stop).Source
$arguments = @('--package-path', $package, '--scratch-path', $scratch,
               'wpk-build', '--prepare-native', '--zig', $zigPath)
if ($Embedded) { $arguments += '--embedded' }
if ($RunTests) { $arguments += '--native-tests' }
$archive = $null
& swift package @arguments | ForEach-Object {
    if ($_ -match '^WPK_NATIVE_ARCHIVE=(.+)$') { $archive = $Matches[1] }
    else { $_ | Out-Host }
}
if ($LASTEXITCODE -or !$archive -or !(Test-Path -LiteralPath $archive)) {
    throw 'SwiftPM native archive build failed.'
}
Write-Output $archive
