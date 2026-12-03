#!/bin/bash
set -euo pipefail

private_directory="${TARGET_BUILD_DIR:?}/${UNLOCALIZED_RESOURCES_FOLDER_PATH:?}/PrivateAssets/twin"
destination="$private_directory/twin-clean.nam"
# An incremental public build can reuse the previous Debug app directory.
if [[ -e "$destination" || -L "$destination" ]]; then
    unlink "$destination"
fi

[[ ${CONFIGURATION:-} == Debug && ${ACTION:-} == build && ${BAREAMP_PRIVATE_TWIN:-NO} == YES ]] || exit 0

source_file="${SRCROOT:?}/LocalAssets/Twin/twin-clean.nam"
if [[ ! -f "$source_file" ]]; then
    echo 'Twin Clean model unavailable'
    exit 0
fi

mkdir -p "$private_directory"
python3 - "$source_file" "$destination" <<'PY'
import hashlib
import json
import math
import sys
from pathlib import Path

source, destination = map(Path, sys.argv[1:])
try:
    data = source.read_bytes()
    model = json.loads(data)
    architecture = model["architecture"]
    rate = model["sample_rate"]
    layers = model["config"]["layers"]
    if (architecture != "WaveNet" or len(layers) != 1
            or layers[0]["channels"] != 8 or layers[0]["bottleneck"] != 8
            or not model["weights"]):
        raise ValueError("expected an A2-Full WaveNet capture")
    if type(rate) not in (int, float) or not math.isfinite(rate) or rate <= 0:
        raise ValueError("expected a positive sample rate")
except (OSError, KeyError, TypeError, ValueError) as error:
    sys.exit(f"error: Twin Clean model unavailable ({error})")

# The exact CLEAN variant must come from the official download; shape alone cannot establish provenance.
destination.write_bytes(data)
print("Twin CLEAN SM57 private model")
print(f"Architecture {architecture}, A2-Full shape, sample rate {rate:g} Hz")
print(f"SHA-256 {hashlib.sha256(data).hexdigest()}")
PY
