# Supplement the win-embedded-swift concurrency profile using matching upstream
# Unicode tables. Only preparation needs the compiler source tree.
function New-WPKUnicodeLibrary {
    param([string]$SwiftSource, [string]$Target, [string]$Work, [string]$Library)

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
        & clang++.exe @unicodeFlags -c $sourceFile -o $nativeObject | Out-Host
        if ($LASTEXITCODE) { throw "Failed to compile $name for $target." }
        $unicodeObjects += $nativeObject
    }
    & lib.exe /nologo "/out:$Library" @unicodeObjects | Out-Host
    if ($LASTEXITCODE) { throw "Failed to archive the Unicode tables for $Target." }
}

function Test-WPKUnicodeLibrary {
    param([string]$Directory, [string]$Identity)

    $library = Join-Path $Directory 'WPKUnicode.lib'
    $manifest = Join-Path $Directory 'manifest.json'
    if (!(Test-Path -LiteralPath $manifest -PathType Leaf) -or
        !(Test-Path -LiteralPath $library -PathType Leaf)) { return $false }
    try {
        $record = Get-Content -LiteralPath $manifest -Encoding UTF8 -Raw | ConvertFrom-Json
        return $record.identity -is [string] -and $record.identity -ceq $Identity -and
            $record.sha256 -is [string] -and $record.sha256 -ceq (Get-FileHash -LiteralPath $library -Algorithm SHA256).Hash
    } catch {
        return $false
    }
}

function Get-WPKEmbeddedSupport {
    param($Info, [string]$Target, [string]$Runtime, [string]$WindowsSDK, [string]$SwiftSource)

    $metadata = Join-Path $Runtime 'win-embedded-swift.json'
    if (!(Test-Path -LiteralPath $metadata -PathType Leaf)) {
        throw "Missing $metadata. Reinstall the matching win-embedded-swift concurrency profile."
    }
    $profile = Get-Content -LiteralPath $metadata -Encoding UTF8 -Raw | ConvertFrom-Json
    if ($Info.target.triple -cne $Target -or $profile.target -isnot [string] -or
        $profile.target -cne $Target -or $profile.compiler -isnot [string] -or
        $profile.compiler -cne $Info.compilerVersion -or $profile.windowsSdk -isnot [string] -or !$profile.windowsSdk) {
        throw "Embedded SDK mismatch. Install the concurrency profile for $($Info.compilerVersion) and $Target."
    }
    $sdk = (Resolve-Path -LiteralPath $profile.windowsSdk).Path.TrimEnd('\', '/')
    if ($WindowsSDK -and (Resolve-Path -LiteralPath $WindowsSDK).Path.TrimEnd('\', '/') -ne $sdk) {
        throw "The Embedded concurrency profile was prepared for a different Windows SDK ($sdk)."
    }

    if ($SwiftSource) {
        $SwiftSource = (Resolve-Path -LiteralPath $SwiftSource).Path
        $version = Get-Content -LiteralPath (Join-Path $SwiftSource 'cmake/SwiftVersion.cmake') -Raw
        $parts = foreach ($part in 'MAJOR', 'MINOR', 'PATCHLEVEL') {
            if ($version -notmatch "(?m)^set\(SWIFT_VERSION_$part\s+([0-9]+)\)") {
                throw "Cannot determine Swift version from $SwiftSource."
            }
            $Matches[1]
        }
        if ($Info.swiftCompilerTag -cne "swift-$($parts -join '.')-RELEASE") {
            throw "Swift sources must match $($Info.swiftCompilerTag)."
        }
    }

    # Include the recipe and the installed runtime binaries so replacing either
    # invalidates this entry even when version numbers and paths are unchanged.
    $identity = [ordered]@{
        compiler = $Info.compilerVersion
        target = $Target
        runtime = $Runtime.ToLowerInvariant()
        sdk = $sdk.ToLowerInvariant()
        profile = (Get-FileHash -LiteralPath $metadata).Hash
        platform = (Get-FileHash -LiteralPath (Join-Path $Runtime 'WinEmbeddedSwiftPlatform.lib')).Hash
        concurrency = (Get-FileHash -LiteralPath (Join-Path $Runtime 'WinEmbeddedSwiftConcurrency.lib')).Hash
        recipe = (Get-FileHash -LiteralPath $PSCommandPath).Hash
    } | ConvertTo-Json -Compress
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $key = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($identity))).Replace('-', '')
    } finally { $sha.Dispose() }
    if (!$env:LOCALAPPDATA) { throw 'LOCALAPPDATA is required for the per-user Embedded cache.' }
    $root = Join-Path $env:LOCALAPPDATA "WebPortingKit/Unicode/$Target"
    $directory = Join-Path $root $key
    $support = [pscustomobject]@{ SDK = $sdk; Library = Join-Path $directory 'WPKUnicode.lib' }
    if (Test-WPKUnicodeLibrary $directory $identity) { return $support }
    if (!$SwiftSource) {
        throw 'Missing or invalid Unicode library. Run swift package wpk-build --prepare-embedded --swift-source PATH with the matching Swift release.'
    }

    # Lock only writers. A fully verified, immutable entry can be shared by
    # concurrent builds. A process exit releases the handle even after a crash.
    [IO.Directory]::CreateDirectory($root) | Out-Null
    $lockPath = Join-Path $root "$key.lock"
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        try {
            $lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
            break
        } catch [IO.IOException] {
            if ($timer.Elapsed.TotalSeconds -ge 120) { throw "Timed out waiting for $lockPath." }
            Start-Sleep -Milliseconds 100
        }
    }
    $stage = Join-Path $root ([guid]::NewGuid().ToString())
    try {
        if (Test-WPKUnicodeLibrary $directory $identity) { return $support }
        $publish = Join-Path $stage 'publish'
        [IO.Directory]::CreateDirectory($publish) | Out-Null
        $output = Join-Path $publish 'WPKUnicode.lib'
        New-WPKUnicodeLibrary -SwiftSource $SwiftSource -Target $Target -Work $stage -Library $output
        $manifest = @{ identity = $identity; sha256 = (Get-FileHash -LiteralPath $output).Hash }
        $manifest | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $publish 'manifest.json') -Encoding UTF8
        if (!(Test-WPKUnicodeLibrary $publish $identity)) { throw 'Unicode library verification failed.' }
        if ([IO.Directory]::Exists($directory)) {
            [IO.Directory]::Move($directory, (Join-Path $stage 'invalid'))
        }
        [IO.Directory]::Move($publish, $directory)
        return $support
    } finally {
        $lock.Dispose()
        if ([IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage, $true) }
    }
}
