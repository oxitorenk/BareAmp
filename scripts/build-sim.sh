#!/bin/bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/build-common.sh"

private_twin=${BAREAMP_PRIVATE_TWIN:-}
case "${1:-}" in
    '') ;;
    --private-twin)
        private_twin=YES
        derived_data=${BAREAMP_DERIVED_DATA:-"$PWD/.build/PrivateDerivedData"}
        ;;
    *)
        echo "Usage: $0 [--private-twin]" >&2
        exit 2
        ;;
esac

generate_project
destination=$(ipad_destination)
run xcodebuild -project BareAmp.xcodeproj -scheme BareAmp -configuration Debug \
    -destination "$destination" -derivedDataPath "$derived_data" "BAREAMP_PRIVATE_TWIN=$private_twin" build
