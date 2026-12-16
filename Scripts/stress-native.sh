#!/usr/bin/env bash
# Repeats real sockets, streaming, flow control and cancellation with varied task scheduling.
# Usage: bash Scripts/stress-native.sh [repetitions] [swift test options...]
set -euo pipefail
repetitions="${1:-20}"
if [[ $# -gt 0 ]]; then shift; fi
if [[ ! "$repetitions" =~ ^[0-9]+$ ]] || (( repetitions < 1 || repetitions > 1000 )); then
    echo 'Repetitions must be between 1 and 1000.' >&2
    exit 2
fi
cd "$(dirname "${BASH_SOURCE[0]}")/.."
filter='NativeStressTests|HTTP2.*Tests|ListenerFailureTests|BodyCancellationTests|POSIXFinishTests|EndpointTests|HTTPConnectionStreamTests|HTTPTransportPolicyTests|HTTPServerLifecycleTests'
swift test "$@" --filter "$filter"
for ((iteration = 1; iteration < repetitions; iteration++)); do
    swift test "$@" --skip-build --filter "$filter"
done
