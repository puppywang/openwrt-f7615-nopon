#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Validate an F7615UV3b MT7916 EEPROM or extract it from the OEM caldata file."""

import argparse
import os
from pathlib import Path

from image_inputs import extract_eeprom


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("--output", type=Path, help="write a new EEPROM file with mode 0600")
    args = parser.parse_args()
    try:
        data = extract_eeprom(args.input.read_bytes())
        if args.output:
            fd = os.open(args.output, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
            with os.fdopen(fd, "wb") as output:
                output.write(data)
        print(f"Validated {len(data)} bytes of MT7916 EEPROM")
    except (ValueError, OSError) as exc:
        parser.exit(1, f"{exc}\n")


if __name__ == "__main__":
    main()
