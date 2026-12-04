#!/usr/bin/env python3
"""Stage amp-owned assets and their notices from the matching source folders."""

import os
from pathlib import Path
import re
import shutil


def stage(amps, resource_root, source_folder, bundle_folder, enabled):
    destination = resource_root / bundle_folder
    if destination.is_symlink():
        destination.unlink()
    elif destination.is_dir():
        shutil.rmtree(destination)
    if not enabled:
        return

    for amp in sorted(amps.iterdir()):
        source = amp / source_folder
        if not source.is_dir():
            continue
        if amp.is_symlink() or source.is_symlink() or not re.fullmatch(r"[a-z0-9_-]+", amp.name):
            raise ValueError(f"Invalid amp asset folder: {source}")
        for file in sorted(source.rglob("*")):
            if file.is_symlink():
                raise ValueError(f"Amp assets must not be symbolic links: {file}")
            if file.is_file() and file.suffix in {".nam", ".wav"}:
                relative = file.relative_to(source)
                target = destination / amp.name / relative
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(file, target)

        if (destination / amp.name).is_dir():
            for name in ("SOURCE.md", "LICENSE"):
                notice = amp / name
                if not notice.is_file() or notice.is_symlink():
                    raise ValueError(f"Missing amp asset notice: {notice}")
                shutil.copyfile(notice, destination / amp.name / name)


def main():
    resources = Path(os.environ["TARGET_BUILD_DIR"]) / os.environ["UNLOCALIZED_RESOURCES_FOLDER_PATH"]
    amps = Path(os.environ["SRCROOT"]) / "BareAmp" / "Amps"
    stage(amps, resources, "Assets", "AmpAssets", True)
    stage(amps, resources, "PreviewAssets", "PreviewAmpAssets", os.environ["CONFIGURATION"] == "Debug")


if __name__ == "__main__":
    main()
