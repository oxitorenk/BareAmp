#!/bin/bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/build-common.sh"

generate_project
run xcodebuild -project BareAmp.xcodeproj -scheme BareAmp -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$derived_data" \
    BAREAMP_PRIVATE_TWIN=NO CODE_SIGNING_ALLOWED=NO build

run python3 scripts/check-distribution.py public-app \
    "$derived_data/Build/Products/Release-iphoneos/BareAmp.app" \
    --inventory "$derived_data/ReleaseInventory.json"
