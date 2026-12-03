#!/bin/bash

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

# Keep the system-wide developer directory intact on machines that select CLT.
if [[ -z ${DEVELOPER_DIR:-} && $(xcode-select -p 2>/dev/null || true) != */Xcode*.app/Contents/Developer && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

derived_data=${BAREAMP_DERIVED_DATA:-"$PWD/.build/DerivedData"}

run() {
    printf '+'
    printf ' %q' "$@"
    printf '\n'
    "$@"
}

generate_project() {
    run xcodebuild -version
    run xcodegen --version
    run xcodegen generate
}

ipad_destination() {
    local device_id
    device_id=$(xcrun simctl list devices available --json | python3 -c '
import json
import sys

runtimes = json.load(sys.stdin)["devices"]
ipads = [
    device for devices in runtimes.values() for device in devices
    if device["isAvailable"] and device["name"].startswith("iPad")
]
if not ipads:
    sys.exit("No available iPad simulator. Install an iOS runtime in Xcode.")
device = next((device for device in ipads if device["state"] == "Booted"), ipads[0])
print(device["udid"])
') || return
    printf 'platform=iOS Simulator,id=%s\n' "$device_id"
}
