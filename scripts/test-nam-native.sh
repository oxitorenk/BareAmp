#!/bin/bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/build-common.sh"

case "${1:-}" in
    '') models=(Tests/Fixtures/test-only-linear-identity.nam) ;;
    --private-twin) models=(Tests/Fixtures/test-only-linear-identity.nam LocalAssets/Twin/twin-clean.nam) ;;
    *) echo "Usage: $0 [--private-twin]" >&2; exit 2 ;;
esac

run python3 scripts/prepare-nam.py
nam=.build/NativeSources/NAM-d3189ed482ded880c128bf312941266c4fa5ceec
eigen=.build/NativeSources/Eigen-bc3b39870ecb690a623a3f49149a358b95c5781d
result=$(mktemp -d "$PWD/.build/nam-parity.XXXXXX")

run xcrun clang++ -std=c++20 -O3 \
    -DNAM_SAMPLE_FLOAT -DNAM_ENABLE_A2_FAST -DEIGEN_MPL2_ONLY -DEIGEN_DONT_PARALLELIZE -DEIGEN_RUNTIME_NO_MALLOC \
    -I Native/NAM -I "$nam/NAM" -I "$nam/Dependencies/nlohmann" -I "$eigen" \
    Native/NAM/NAMProcessor.cpp Tests/Native/NAMParity.cpp "$nam"/NAM/*.cpp "$nam"/NAM/wavenet/*.cpp \
    -o "$result/nam-parity"
run "$result/nam-parity" "${models[@]}"
