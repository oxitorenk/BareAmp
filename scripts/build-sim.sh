#!/bin/bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/build-common.sh"

generate_project
destination=$(ipad_destination)
run xcodebuild -project BareAmp.xcodeproj -scheme BareAmp -configuration Debug \
    -destination "$destination" -derivedDataPath "$derived_data" build
