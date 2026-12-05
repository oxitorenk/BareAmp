#!/bin/bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/build-common.sh"

mkdir -p "$PWD/.build"
baseline=$(mktemp -d "$PWD/.build/baseline.XXXXXX")
export BAREAMP_DERIVED_DATA="$baseline/DerivedData"

run git rev-parse HEAD
generate_project
run xcodebuild -resolvePackageDependencies -project BareAmp.xcodeproj -scheme BareAmp
BAREAMP_PRIVATE_TWIN=NO run scripts/build-sim.sh
BAREAMP_DERIVED_DATA="$baseline/TestDerivedData" run scripts/test-sim.sh
run scripts/build-release.sh

products="$BAREAMP_DERIVED_DATA/Build/Products"
for app in "$products/Debug-iphonesimulator/BareAmp.app" "$products/Release-iphoneos/BareAmp.app"; do
    test -d "$app"
    unexpected_model=$(find "$app" -type f \( -path '*/PrivateAssets/*' -o -name 'test-only-linear-identity.nam' \) -print)
    if [[ -n "$unexpected_model" ]]; then
        printf 'Unexpected private or test model in %s\n%s\n' "$app" "$unexpected_model" >&2
        exit 1
    fi
done
release_app="$products/Release-iphoneos/BareAmp.app"
if [[ -e "$release_app/PreviewAmpAssets" ]]; then
    printf 'Unexpected preview amp assets in %s\n' "$release_app" >&2
    exit 1
fi
printf 'Baseline passed. Build products: %s\n' "$products"
