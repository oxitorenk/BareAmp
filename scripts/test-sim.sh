#!/bin/bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/build-common.sh"

derived_data=${BAREAMP_DERIVED_DATA:-"$PWD/.build/TestDerivedData"}

generate_project
destination=$(ipad_destination)
mkdir -p "$PWD/.build"
result_dir=$(mktemp -d "$PWD/.build/test.XXXXXX")
result_bundle="$result_dir/BareAmp.xcresult"
run xcodebuild -project BareAmp.xcodeproj -scheme BareAmp -configuration Debug \
    -destination "$destination" -derivedDataPath "$derived_data" \
    -parallel-testing-enabled NO -resultBundlePath "$result_bundle" BAREAMP_PRIVATE_TWIN=NO test
