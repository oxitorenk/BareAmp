#!/bin/bash
set -euo pipefail

private_root="${TARGET_BUILD_DIR:?}/${UNLOCALIZED_RESOURCES_FOLDER_PATH:?}/PrivateAssets"
private_directory="$private_root/twin-reverb-65"
destination="$private_directory/twin-clean.nam"
# An incremental public build can reuse a Debug bundle under either catalog ID.
for model in "$destination" "$private_root/twin/twin-clean.nam"; do
    if [[ -e "$model" || -L "$model" ]]; then
        unlink "$model"
    fi
done

# Keep unrelated files and nonempty directories in the bundle.
for directory in "$private_directory" "$private_root/twin" "$private_root"; do
    rmdir "$directory" 2>/dev/null || true
done

[[ ${CONFIGURATION:-} == Debug && ${ACTION:-} == build &&
   ${DEPLOYMENT_LOCATION:-NO} == NO && -z ${CI:-} ]] || exit 0
case "${BAREAMP_PRIVATE_TWIN:-}" in
    ''|YES) ;;
    NO) exit 0 ;;
    *)
        echo 'error: BAREAMP_PRIVATE_TWIN must be empty, YES or NO.' >&2
        exit 1
        ;;
esac

source_file="${SRCROOT:?}/LocalAssets/Twin/twin-clean.nam"
if [[ ! -e "$source_file" && ! -L "$source_file" ]]; then
    echo 'Twin Clean model unavailable. Add LocalAssets/Twin/twin-clean.nam and rebuild.'
    exit 0
fi

python3 - "$source_file" "$destination" <<'PY'
import hashlib
import sys
from pathlib import Path

source, destination = map(Path, sys.argv[1:])
expected = "72f5bbb3c92ded38f2306c4888f1d4128ac391d7f4cc1dab24f3ccad8310ba7a"
hint = f"{source}: expected Auto Guitar Rig A2 Default CLEAN SM57 (756222), SHA-256 {expected}"
try:
    data = source.read_bytes()
except OSError as error:
    sys.exit(f"error: {hint}. Cannot read model: {error}")
digest = hashlib.sha256(data).hexdigest()
if digest != expected:
    sys.exit(f"error: {hint}. Found SHA-256 {digest}.")

destination.parent.mkdir(parents=True, exist_ok=True)
destination.write_bytes(data)
print("Auto Guitar Rig Twin CLEAN SM57 private model")
print("Architecture SlimmableContainer (A2-Lite and A2-Full WaveNet), sample rate 48000 Hz")
print(f"SHA-256 {digest}")
PY
