#!/usr/bin/env bash
# Compatibility entry point for the SwiftPM command plugin.
set -euo pipefail
global=()
plugin=(--embedded)
while (( $# )); do
    case "$1" in
        --product)
            if (( $# < 2 )) || [[ -z "$2" || "$2" == --* ]]; then
                echo '--product requires an executable name' >&2
                exit 2
            fi
            plugin+=("$1" "$2")
            shift 2 ;;
        --product=*) plugin+=("$1"); shift ;;
        *) global+=("$1"); shift ;;
    esac
done
exec swift package "${global[@]}" wpk-build "${plugin[@]}"
