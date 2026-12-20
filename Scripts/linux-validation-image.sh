# Shared by the standard and Embedded Docker runners. An explicit image is
# owned by the caller. Build the pinned local default on first use only.
prepare_linux_validation_image() {
    local override="$1" platform="$2"
    if ! command -v docker >/dev/null 2>&1 && [[ -x /Applications/Docker.app/Contents/Resources/bin/docker ]]; then
        export PATH="/Applications/Docker.app/Contents/Resources/bin:$PATH"
    fi
    package_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    validation_image="${override:-webportingkit-swift-validation:6.4.3-zig0.17}"
    docker_flags=(--rm --init)
    local build_flags=(--build-arg SWIFT_VERSION=6.4.3-noble)
    if [[ -n "$platform" ]]; then
        docker_flags+=(--platform "$platform")
        build_flags+=(--platform "$platform")
        if [[ -z "$override" ]]; then validation_image+="-${platform//\//-}"; fi
    fi
    if [[ -z "$override" ]] && ! docker image inspect "$validation_image" >/dev/null 2>&1; then
        docker build "${build_flags[@]}" --file "$package_directory/Scripts/LinuxValidation.Dockerfile" \
            --tag "$validation_image" "$package_directory/Scripts"
    fi
}
