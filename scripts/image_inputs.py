#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Board input formats and unique build-time image placeholders."""

import hashlib
import sys
from pathlib import Path


EEPROM_SIZE = 4096
MICROCODE_SIZE = 103456
MICROCODE_SHA256 = "af2b2dc17ceb4e1abfbaf15a575d8bb37c15dc79598969cf9b9fd99b143ce3cf"
EEPROM_PLACEHOLDER = hashlib.shake_256(b"F7615UV3b image kit EEPROM v1").digest(EEPROM_SIZE)
MICROCODE_PLACEHOLDER = hashlib.shake_256(b"F7615UV3b image kit OEM microcode v1").digest(MICROCODE_SIZE)


def extract_eeprom(data):
    if len(data) not in (EEPROM_SIZE, 196608):
        raise ValueError("expected an EEPROM or the 196608-byte OEM caldata file")
    eeprom = data[:EEPROM_SIZE]
    if eeprom[:2] != b"\x16\x79":
        raise ValueError("expected MT7916 chip ID 0x7916")
    if eeprom[0x19a] or any(data[EEPROM_SIZE:]):
        raise ValueError("this image profile requires the F7615 calibration layout without precal data")
    return eeprom


def read_microcode(path):
    data = path.read_bytes()
    if len(data) != MICROCODE_SIZE or hashlib.sha256(data).hexdigest() != MICROCODE_SHA256:
        raise ValueError("OEM NPU microcode checksum does not match the supported F7615 revision")
    return data


def replace_once(component, placeholder, data):
    if len(data) != len(placeholder) or component.count(placeholder) != 1:
        raise ValueError("image component has an invalid input slot")
    return component.replace(placeholder, data, 1)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 image_inputs.py PLACEHOLDER_DIRECTORY")
    directory = Path(sys.argv[1])
    directory.mkdir(parents=True, exist_ok=True)
    (directory / "f7615-mt7916-eeprom.bin").write_bytes(EEPROM_PLACEHOLDER)
    (directory / "f7615-mcode-mtk.bin").write_bytes(MICROCODE_PLACEHOLDER)
