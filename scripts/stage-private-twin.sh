#!/bin/bash
set -euo pipefail

private_root="${TARGET_BUILD_DIR:?}/${UNLOCALIZED_RESOURCES_FOLDER_PATH:?}/PrivateAssets"
eligible=NO
if [[ ${CONFIGURATION:-} == Debug && ${ACTION:-} == build &&
      ${DEPLOYMENT_LOCATION:-NO} == NO && -z ${CI:-} ]]; then
    eligible=YES
fi

python3 - "${SRCROOT:?}" "$private_root" "$eligible" "${BAREAMP_PRIVATE_TWIN:-}" <<'PY'
import hashlib
import json
import sys
from pathlib import Path

root, private_root = map(Path, sys.argv[1:3])
eligible, mode = sys.argv[3:]
models = json.loads((root / "Config/PrivateModels.json").read_text())
for model in models:
    for relative in [model["resource"], *model["obsoleteResources"]]:
        destination = private_root / relative
        destination.unlink(missing_ok=True)
        try:
            destination.parent.rmdir()
        except OSError:
            pass
try:
    private_root.rmdir()
except OSError:
    pass

if eligible != "YES" or mode == "NO":
    raise SystemExit(0)
if mode not in ("", "YES"):
    sys.exit("error: BAREAMP_PRIVATE_TWIN must be empty, YES or NO.")

verified = []
for model in models:
    source = root / "LocalAssets" / model["source"]
    if not source.exists() and not source.is_symlink():
        continue
    hint = f"{source}: expected {model['variant']}, SHA-256 {model['sha256']}"
    try:
        data = source.read_bytes()
    except OSError as error:
        sys.exit(f"error: {hint}. Cannot read model: {error}")
    digest = hashlib.sha256(data).hexdigest()
    if digest != model["sha256"]:
        sys.exit(f"error: {hint}. Found SHA-256 {digest}.")
    verified.append((private_root / model["resource"], data))

for destination, data in verified:
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(data)
PY
