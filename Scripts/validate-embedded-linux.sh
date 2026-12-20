#!/usr/bin/env bash
# Build and run the independent Embedded Swift consumer in Docker.
set -euo pipefail

configuration="${1:-debug}"
case "$configuration" in
    debug|release) ;;
    *) echo 'Usage: validate-embedded-linux.sh [debug|release]' >&2; exit 2 ;;
esac

source "$(dirname "${BASH_SOURCE[0]}")/linux-validation-image.sh"
prepare_linux_validation_image "${WPK_EMBEDDED_IMAGE:-}" "${WPK_EMBEDDED_PLATFORM:-}"
docker run "${docker_flags[@]}" \
    --mount "type=bind,source=$package_directory,target=/input,readonly" \
    --workdir /input/Tools/HTTP1Smoke \
    "$validation_image" bash -euo pipefail -c '
        swift --version
        /input/Scripts/build-embedded-linux.sh --scratch-path /tmp/build --configuration "$1"
        binary="/tmp/build/$1/HTTP1Smoke"
        dependencies="$(readelf -d "$binary")"
        if grep -Eq "\[lib(swift|Foundation|dispatch|ssl|crypto)" <<<"$dependencies"; then
            echo "Unexpected shared library in the Embedded Swift consumer" >&2
            grep NEEDED <<<"$dependencies" >&2
            exit 1
        fi
        timeout 30 "$binary"
        cd /input/Tools/ApplicationSmoke
        /input/Scripts/build-embedded-linux.sh --scratch-path /tmp/application --configuration "$1"
        timeout 30 bash /input/Scripts/check-application.sh "/tmp/application/$1/ApplicationSmoke"
    ' bash "$configuration"
