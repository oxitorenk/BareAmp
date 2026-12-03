#!/usr/bin/env python3
"""Generate BareAmp's mono test-only identity model without a capture or training.

NAM Core d3189ed482ded880c128bf312941266c4fa5ceec registers "Linear" in
NAM/linear.cpp. A single unit coefficient and no bias produce y[n] = x[n].
The fixture explicitly declares the 0.5.4 file format and 48 kHz sample rate.
"""

import json
from pathlib import Path


MODEL = {
    "version": "0.5.4",
    "architecture": "Linear",
    "config": {
        "in_channels": 1,
        "out_channels": 1,
        "receptive_field": 1,
        "bias": False,
    },
    "weights": [1.0],
    "sample_rate": 48000,
    "metadata": {
        "name": "BareAmp test-only linear identity",
        "modeled_by": "BareAmp",
    },
}


if __name__ == "__main__":
    fixture = Path(__file__).with_name("test-only-linear-identity.nam")
    fixture.write_text(json.dumps(MODEL, indent=2) + "\n", encoding="utf-8")
