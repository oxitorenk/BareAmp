#!/bin/bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/build-common.sh"

if [[ $# != 1 ]]; then
    echo "Usage: $0 <pinned Airwindows PocketVerbs directory>" >&2
    exit 2
fi

reference=$1
# PocketVerbs files at Airwindows commit 3db867bb543dc19a334e77736873a3010e7ffa97.
printf '%s  %s\n' \
    cee6216b01ec4a8f7ad241bd1c5332ffcfbb15edd52a25df45e299bd6868dfd4 "$reference/PocketVerbs.h" \
    c86d9e9f41d2f455ba2755da2440d984c3722b1d0d708f038c7fbaa27dd02a67 "$reference/PocketVerbs.cpp" \
    814a6b641c4fff5607071b2ec03e70984993de14d52dd85fd8996b3359e7c9a6 "$reference/PocketVerbsProc.cpp" \
    | shasum -a 256 -c -

mkdir -p "$PWD/.build"
result=$(mktemp -d "$PWD/.build/spring-parity.XXXXXX")

# Test-only host declarations for compiling the unmodified reference offline.
cat > "$result/audioeffectx.h" <<'HOST'
#pragma once
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>

using VstInt32 = std::int32_t;
using audioMasterCallback = void*;
enum VstPlugCategory { kPlugCategEffect };
constexpr int kVstMaxProgNameLen = 24;
constexpr int kVstMaxParamStrLen = 8;
constexpr int kVstMaxProductStrLen = 64;
constexpr int kVstMaxVendorStrLen = 64;

inline void vst_strncpy(char* out, const char* value, int size) { std::snprintf(out, size, "%s", value); }
inline void float2string(float value, char* out, int size) { std::snprintf(out, size, "%f", value); }

class AudioEffect {};
class AudioEffectX : public AudioEffect {
public:
    AudioEffectX(audioMasterCallback, int, int) {}
    void setNumInputs(int) {}
    void setNumOutputs(int) {}
    void setUniqueID(unsigned long) {}
    void canProcessReplacing() {}
    void canDoubleReplacing() {}
    void programsAreChunks(bool) {}
};
HOST

run xcrun clang++ -std=c++20 -O3 -ffp-contract=off -Wno-unused-value \
    -I Native/NAM -I "$result" -I "$reference" Tests/Native/PocketVerbsSpringParity.cpp \
    "$reference/PocketVerbs.cpp" "$reference/PocketVerbsProc.cpp" -o "$result/spring-parity"
run "$result/spring-parity"
