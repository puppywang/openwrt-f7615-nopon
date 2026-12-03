#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Validate an F7615UV3b MT7916 EEPROM or extract it from the OEM caldata file."""

import argparse
import os
from pathlib import Path


EEPROM_SIZE = 4096


def extract(data):
    if len(data) not in (EEPROM_SIZE, 196608):
        raise ValueError("expected an EEPROM or the 196608-byte OEM caldata file")
    eeprom = data[:EEPROM_SIZE]
    if eeprom[:2] != b"\x16\x79":
        raise ValueError("expected MT7916 chip ID 0x7916")
    if eeprom[0x19a] or any(data[EEPROM_SIZE:]):
        raise ValueError("this image profile requires the F7615 calibration layout without precal data")
    return eeprom


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("--output", type=Path, help="write a new EEPROM file with mode 0600")
    args = parser.parse_args()
    try:
        data = extract(args.input.read_bytes())
        if args.output:
            fd = os.open(args.output, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
            with os.fdopen(fd, "wb") as output:
                output.write(data)
        print(f"Validated {len(data)} bytes of MT7916 EEPROM")
    except (ValueError, OSError) as exc:
        parser.exit(1, f"{exc}\n")


if __name__ == "__main__":
    main()
