#!/bin/bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/build-common.sh"

if [[ $# -lt 1 || $# -gt 2 || -z $1 || ( $# == 2 && $2 != --optimized ) ]]; then
    printf 'Usage: %s <physical-iPad-id> [--optimized]\n' "$0" >&2
    exit 2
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
run python3 - "$app" <<'PYTHON'
import json
import sys
from pathlib import Path

bundle = Path(sys.argv[1]) / "PrivateAssets"
models = json.loads(Path("Config/PrivateModels.json").read_text())
count = 0
for model in models:
    source = Path("LocalAssets") / model["source"]
    resource = bundle / model["resource"]
    if source.is_file():
        if source.read_bytes() != resource.read_bytes():
            sys.exit(f"Staged model differs from {source}")
        count += 1
    elif resource.exists():
        sys.exit(f"Unexpected staged model: {resource}")
if not count:
    sys.exit("Supply at least one verified model in LocalAssets.")
PYTHON
run codesign --verify --strict "$app"
run xcrun devicectl device install app --device "$1" "$app"
