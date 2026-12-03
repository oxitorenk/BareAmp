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

[[ ${CONFIGURATION:-} == Debug && ${ACTION:-} == build && ${BAREAMP_PRIVATE_TWIN:-NO} == YES ]] || exit 0

source_file="${SRCROOT:?}/LocalAssets/Twin/twin-clean.nam"
if [[ ! -f "$source_file" ]]; then
    echo 'Twin Clean model unavailable'
    exit 0
fi

mkdir -p "$private_directory"
python3 - "$source_file" "$destination" <<'PY'
import hashlib
import sys
from pathlib import Path

source, destination = map(Path, sys.argv[1:])
expected = "72f5bbb3c92ded38f2306c4888f1d4128ac391d7f4cc1dab24f3ccad8310ba7a"
data = source.read_bytes()
digest = hashlib.sha256(data).hexdigest()
if digest != expected:
    sys.exit(f"error: Twin Clean model unavailable (CLEAN SM57 SHA-256 mismatch: {digest})")

destination.write_bytes(data)
print("Auto Guitar Rig Twin CLEAN SM57 private model")
print("Architecture SlimmableContainer (A2-Lite and A2-Full WaveNet), sample rate 48000 Hz")
print(f"SHA-256 {digest}")
PY
