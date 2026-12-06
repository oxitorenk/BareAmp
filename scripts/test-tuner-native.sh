#!/bin/bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/build-common.sh"

run python3 scripts/prepare-nam.py
read -r q_pin infra_pin < <(python3 -c '
import json
from pathlib import Path
pins = {entry["name"]: entry["commit"] for entry in json.loads(Path("Dependencies.lock").read_text())["sources"]}
print(pins["Cycfi q"], pins["Cycfi infra"])
')
mkdir -p .build
result=$(mktemp -d "$PWD/.build/tuner-native.XXXXXX")
run xcrun clang++ -std=c++20 -O2 -I Native/NAM \
    -I ".build/NativeSources/CycfiQ-$q_pin/q_lib/include" \
    -I ".build/NativeSources/CycfiInfra-$infra_pin/include" \
    Tests/Native/TunerDetector.cpp -o "$result/tuner"
run "$result/tuner"
