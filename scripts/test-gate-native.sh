#!/bin/bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/build-common.sh"

if [[ $# != 2 ]]; then
    echo "Usage: $0 <pinned TONE3000 header directory> <JUCE 9.0.6 checkout>" >&2
    exit 2
fi

reference=$1
juce=$2/modules
# TONE3000 plugin/include/NoiseGate.h at 83dea9e8584f3d038486a49407d14010a171cdf8.
printf '%s  %s\n' cd0d251ec548d0acd8a2431396aeb1a15a9711de9bad873414fde54ab9d1523c \
    "$reference/NoiseGate.h" | shasum -a 256 -c -
mkdir -p "$PWD/.build"
result=$(mktemp -d "$PWD/.build/gate-parity.XXXXXX")

# JUCE is linked only into this standalone macOS comparison executable.
run xcrun clang++ -std=c++20 -O2 -ffp-contract=off \
    -DJUCE_GLOBAL_MODULE_SETTINGS_INCLUDED=1 -DJUCE_USE_CURL=0 \
    -I Native/NAM -I "$reference" -I "$juce" \
    Tests/Native/NoiseGateParity.cpp \
    "$juce/juce_audio_basics/juce_audio_basics.mm" \
    "$juce/juce_core/juce_core.mm" "$juce/juce_core/juce_core_CompilationTime.cpp" \
    -framework Foundation -framework CoreAudio -framework Security -framework IOKit \
    -framework Accelerate -framework AppKit -framework Carbon -lz -o "$result/gate-parity"
run "$result/gate-parity"
