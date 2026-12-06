#!/usr/bin/env python3
"""Check public source or a staged iPad app and emit a license inventory."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
PRIVATE_MODELS = {model["sha256"] for model in json.loads((ROOT / "Config/PrivateModels.json").read_text())}
ASSET_SUFFIXES = {".nam", ".wav", ".aif", ".aiff", ".caf", ".mp3", ".flac", ".m4a"}
PRIVATE_PATHS = {"LocalAssets", "PrivateAssets", "LocalSigning.xcconfig"}
SENSITIVE_SUFFIXES = {".p12", ".p8", ".key", ".mobileprovision", ".xcresult", ".trace", ".log", ".zip", ".ipa"}
CREDENTIAL = re.compile(rb"-----BEGIN [A-Z ]*PRIVATE KEY-----|gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{40,}")


def paths(root, channel):
    if channel == "public-source":
        tracked = subprocess.check_output(["git", "-C", str(root), "ls-files", "-z"])
        return [root / name for name in tracked.decode().split("\0") if name]
    return sorted(root.rglob("*"))


def check(root, channel):
    policy = json.loads((ROOT / "Config/DistributionAssets.json").read_text())[channel]
    assets = []
    for file in paths(root, channel):
        relative = file.relative_to(root)
        parts = set(relative.parts)
        if parts & PRIVATE_PATHS or (channel == "public-app" and "PreviewAmpAssets" in parts):
            raise ValueError(f"Private path in {channel}: {relative}")
        if file.is_symlink() or relative.suffix.lower() in SENSITIVE_SUFFIXES:
            raise ValueError(f"Unapproved artifact in {channel}: {relative}")
        if not file.is_file():
            if file.is_dir():
                continue
            raise ValueError(f"Missing file in {channel}: {relative}")

        data = file.read_bytes()
        digest = hashlib.sha256(data).hexdigest()
        if digest in PRIVATE_MODELS:
            raise ValueError(f"Private NAM capture in {channel}: {relative}")
        header = data[:8192].lstrip()
        wave = data[:4] in {b"RIFF", b"RF64"} and data[8:12] == b"WAVE"
        nam = header.startswith(b"{") and b'"architecture"' in header and b'"weights"' in header
        if relative.suffix.lower() in ASSET_SUFFIXES or wave or nam or relative.as_posix() in policy:
            grant = policy.get(relative.as_posix(), {})
            if not all(grant.get(field) for field in ("sha256", "license", "approval")):
                raise ValueError(f"Missing {channel} asset approval: {relative}")
            if digest != grant["sha256"]:
                raise ValueError(f"Asset hash mismatch in {channel}: {relative}")
            assets.append({"path": relative.as_posix(), **grant})
        if b"\x00" not in data and CREDENTIAL.search(data):
            raise ValueError(f"Credential pattern in {channel}: {relative}")

    notice_root = root / "ThirdPartyNotices"
    dependencies = json.loads((ROOT / "Dependencies.lock").read_text())["sources"]
    for entry in dependencies:
        for notice in entry["notices"]:
            bundled = notice_root / notice
            expected = ROOT / "ThirdPartyNotices" / notice
            if not bundled.is_file() or bundled.read_bytes() != expected.read_bytes():
                raise ValueError(f"Missing or changed dependency notice: {notice}")

    return {
        "channel": channel,
        "assets": assets,
        "dependencies": [
            {**{key: entry[key] for key in ("name", "commit", "license", "notices")},
             "use": "runtime" if entry.get("usedPaths") else "reference-or-provenance"}
            for entry in dependencies
        ],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("channel", choices=("public-source", "public-app"))
    parser.add_argument("root", type=Path)
    parser.add_argument("--inventory", type=Path)
    args = parser.parse_args()
    try:
        if not args.root.is_dir():
            raise ValueError(f"Missing source or app directory: {args.root}")
        result = check(args.root, args.channel)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
    if args.inventory:
        args.inventory.write_text(json.dumps(result, indent=2) + "\n")
    print(f"{args.channel} passed: {len(result['assets'])} approved audio assets")


if __name__ == "__main__":
    main()
