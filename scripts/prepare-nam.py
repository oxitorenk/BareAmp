#!/usr/bin/env python3
"""Prepare checked upstream sources used by the native Xcode target."""

import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import shutil
import tarfile
from tempfile import TemporaryDirectory
from urllib.request import urlopen


ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / ".build" / "NativeSources"


def prepare(entry, directory, required_path, selected_paths):
    destination = CACHE / f"{directory}-{entry['commit']}"
    if (destination / required_path).is_file():
        return

    archive = entry["archive"]
    with TemporaryDirectory(dir=CACHE) as temp:
        temporary = Path(temp)
        download = temporary / "source.tar.gz"
        with urlopen(archive["url"], timeout=60) as response, download.open("wb") as output:
            shutil.copyfileobj(response, output)

        digest = hashlib.sha256(download.read_bytes()).hexdigest()
        if digest != archive["sha256"]:
            raise ValueError(f"{entry['name']} archive SHA-256 mismatch")

        extracted = temporary / "source"
        with tarfile.open(download, "r:gz") as source:
            for member in source:
                relative = PurePosixPath(*PurePosixPath(member.name).parts[1:])
                if not member.isfile() or not any(
                    relative == path or path in relative.parents for path in selected_paths
                ):
                    continue
                if ".." in relative.parts or relative.is_absolute():
                    raise ValueError(f"Invalid source archive path: {member.name}")

                file = extracted / relative
                file.parent.mkdir(parents=True, exist_ok=True)
                with source.extractfile(member) as contents, file.open("wb") as output:
                    shutil.copyfileobj(contents, output)

        if not (extracted / required_path).is_file():
            raise ValueError(f"{entry['name']} archive did not contain {required_path}")

        try:
            os.rename(extracted, destination)
        except OSError:
            # Another project generation may have prepared the same immutable checkout.
            if not (destination / required_path).is_file():
                raise


def main():
    lock = json.loads((ROOT / "Dependencies.lock").read_text(encoding="utf-8"))
    sources = {entry["name"]: entry for entry in lock["sources"]}
    CACHE.mkdir(parents=True, exist_ok=True)
    prepare(
        sources["NeuralAmpModelerCore"],
        "NAM",
        "NAM/get_dsp.cpp",
        {PurePosixPath(path) for path in ("NAM", "Dependencies/nlohmann/json.hpp", "LICENSE")},
    )
    prepare(
        sources["AudioDSPTools cabinet"],
        "AudioDSPTools",
        "dsp/Resample.h",
        {PurePosixPath(path) for path in ("dsp/Resample.h", "LICENSE")},
    )
    prepare(
        sources["Eigen for NAM"],
        "Eigen",
        "unsupported/Eigen/src/FFT/kissfft_impl.h",
        {PurePosixPath(path) for path in (
            "Eigen", "unsupported/Eigen/FFT", "unsupported/Eigen/src/FFT/InternalHeaderCheck.h",
            "unsupported/Eigen/src/FFT/kissfft_impl.h",
            "COPYING.MPL2", "COPYING.BSD", "COPYING.MINPACK", "COPYING.APACHE"
        )},
    )

    for name, directory, header in (
        ("Cycfi q", "CycfiQ", "q_lib/include/q/pitch/pitch_detector.hpp"),
        ("Cycfi infra", "CycfiInfra", "include/infra/support.hpp"),
    ):
        entry = sources[name]
        prepare(entry, directory, header, {PurePosixPath(path) for path in entry["usedPaths"]})


if __name__ == "__main__":
    main()
