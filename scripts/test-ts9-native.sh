#!/bin/bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/build-common.sh"

mkdir -p "$PWD/.build"
result=$(mktemp -d "$PWD/.build/ts9-test.XXXXXX")
run xcrun clang++ -std=c++20 -O3 -I Native/NAM Tests/Native/TS9ProcessorTests.cpp -o "$result/ts9-test"
run "$result/ts9-test"
