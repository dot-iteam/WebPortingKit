#!/usr/bin/env bash
# Run from the consuming package directory. All selected Swift targets must support Embedded Swift.
set -euo pipefail

if [[ "$(uname -s)" != Linux ]]; then
    echo 'This build helper requires a Linux Swift 6.4 toolchain.' >&2
    exit 2
fi

target_info="$(swift -print-target-info)"
triple="$(sed -nE 's/ *"triple": "([^"]+)".*/\1/p' <<<"$target_info")"
resource_path="$(sed -nE 's/ *"runtimeResourcePath": "([^"]+)".*/\1/p' <<<"$target_info")"
runtime="$resource_path/embedded/$triple"

# Explicit archive paths avoid selecting the full Swift shared libraries of the same name.
# Swift Build also passes these Swift flags through to the final linker driver.
flags=(
    -Xswiftc -enable-experimental-feature -Xswiftc Embedded
    -Xswiftc -whole-module-optimization
    -Xlinker --gc-sections -Xlinker --no-export-dynamic
)
for library in swift_Concurrency swift_ConcurrencyDefaultExecutor swiftEmbeddedPlatformPOSIX \
               swiftExclusivityC11ThreadLocal swiftUnicodeDataTables; do
    archive="$runtime/lib$library.a"
    if [[ ! -f "$archive" ]]; then
        echo "Missing Embedded Swift runtime archive $archive" >&2
        exit 1
    fi
    flags+=(-Xlinker "$archive")
done

exec swift build "${flags[@]}" -Xlinker -lstdc++ -Xlinker -lm "$@"
