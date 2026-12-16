#!/usr/bin/env bash
# Run from any directory. Source is read-only; all writes stay in a dedicated Docker volume.
set -euo pipefail

configuration="${1:-debug}"
case "$configuration" in
    debug|release) ;;
    *) echo 'Usage: validate-linux.sh [debug|release]' >&2; exit 2 ;;
esac

if ! command -v docker >/dev/null 2>&1 && [[ -x /Applications/Docker.app/Contents/Resources/bin/docker ]]; then
    export PATH="/Applications/Docker.app/Contents/Resources/bin:$PATH"
fi
package_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Override with a digest or another compatible toolchain when investigating version differences.
validation_image="${WPK_LINUX_IMAGE:-webportingkit-swift-validation:6.4.3}"
validation_volume="${WPK_LINUX_VOLUME:-webportingkit-linux-validation}"
if [[ -z "${WPK_LINUX_IMAGE:-}" ]] && ! docker image inspect "$validation_image" >/dev/null 2>&1; then
    docker build --build-arg SWIFT_VERSION=6.4.3-noble \
        --file "$package_directory/Scripts/LinuxValidation.Dockerfile" \
        --tag "$validation_image" "$package_directory/Scripts"
fi

# The volume is dedicated to this script. Refresh only its source snapshot; preserve build caches.
docker run --rm --init \
    --mount "type=bind,source=$package_directory,target=/input,readonly" \
    --mount "type=volume,source=$validation_volume,target=/validation" \
    --env "WPK_COVERAGE=${WPK_COVERAGE:-0}" \
    --env "WPK_SANITIZER=${WPK_SANITIZER:-}" \
    --env "WPK_SANITIZER_BASELINE=${WPK_SANITIZER_BASELINE:-0}" \
    "$validation_image" bash -euo pipefail -c '
        exec 9>/validation/runner.lock
        flock 9
        rm -rf /validation/source
        mkdir -p /validation/source
        tar -C /input --exclude=.build --exclude=./.git --exclude=./.swiftpm \
            --exclude=.DS_Store -cf - . | tar -C /validation/source -xf -
        cd /validation/source
        swift --version
        uname -sm
        if [[ ! -x /usr/bin/curl ]]; then
            echo "Linux TLS integration tests require /usr/bin/curl with HTTP2 support. See README.md for validation image setup." >&2
            exit 1
        fi
        /usr/bin/curl --version
        if [[ "$(/usr/bin/curl --version)" != *HTTP2* ]]; then
            echo "Linux TLS integration tests require curl with HTTP2 support." >&2
            exit 1
        fi
        test_flags=()
        if [[ "$WPK_COVERAGE" == 1 ]]; then test_flags+=(--enable-code-coverage); fi
        case "$WPK_SANITIZER" in
            "") ;;
            address|thread) test_flags+=(--sanitize="$WPK_SANITIZER" --disable-xctest) ;;
            *) echo "Unsupported sanitizer: $WPK_SANITIZER" >&2; exit 2 ;;
        esac
        if [[ "$WPK_SANITIZER_BASELINE" == 1 ]]; then
            [[ "$WPK_SANITIZER" == address ]] || { echo "Baseline requires address sanitizer" >&2; exit 2; }
            [[ "$(swift --version)" == *"Swift version 6.4.2 "* ]] || { echo "Baseline is validated only for Swift 6.4.2" >&2; exit 2; }
            export LSAN_OPTIONS="suppressions=/input/Scripts/lsan-swift-6.4.2.supp:print_suppressions=1"
        fi
        swift test "${test_flags[@]}" --scratch-path /validation/build --jobs 4 --configuration "$1"
    ' bash "$configuration"
