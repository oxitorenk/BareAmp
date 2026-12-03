#!/bin/bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/build-common.sh"

if [[ $# -lt 1 || $# -gt 2 || -z $1 || ( $# == 2 && $2 != --optimized ) ]]; then
    printf 'Usage: %s <physical-iPad-id> [--optimized]\n' "$0" >&2
    exit 2
fi

if [[ ! -f LocalAssets/Twin/twin-clean.nam ]]; then
    printf 'Twin Clean model unavailable\n' >&2
    exit 1
fi

settings=(BAREAMP_PRIVATE_TWIN=YES)
if [[ ${2:-} == --optimized ]]; then
    # Keep private-model staging while using optimized device binaries.
    settings+=(SWIFT_OPTIMIZATION_LEVEL=-O GCC_OPTIMIZATION_LEVEL=3 ENABLE_TESTABILITY=NO)
fi

derived_data=${BAREAMP_DERIVED_DATA:-"$PWD/.build/PrivateDeviceDerivedData"}
run git rev-parse HEAD
generate_project
run xcodebuild -project BareAmp.xcodeproj -scheme BareAmp -configuration Debug \
    -destination "platform=iOS,id=$1" -derivedDataPath "$derived_data" \
    "${settings[@]}" -allowProvisioningUpdates build

built_app="$derived_data/Build/Products/Debug-iphoneos/BareAmp.app"
# Synced workspaces can restore Finder metadata after it is removed in place.
# Stage a clean copy outside the workspace and verify the exact bundle installed.
install_dir=$(mktemp -d "${TMPDIR:-/tmp}/bareamp-device.XXXXXX")
trap 'rm -rf -- "$install_dir"' EXIT
app="$install_dir/BareAmp.app"
run ditto --noextattr --norsrc "$built_app" "$app"
cmp LocalAssets/Twin/twin-clean.nam "$app/PrivateAssets/twin-reverb-65/twin-clean.nam"
run codesign --verify --strict "$app"
run xcrun devicectl device install app --device "$1" "$app"
