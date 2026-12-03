#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Assemble F7615UV3b images from a precompiled kit and local board data."""

import argparse
import gzip
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile

from image_inputs import (
    EEPROM_PLACEHOLDER,
    MICROCODE_PLACEHOLDER,
    extract_eeprom,
    read_microcode,
    replace_once,
)


COMPONENTS = ("Image.gz.template", "f7615.dtb.template", "f7615-root.squashfs")
ARTIFACTS = ("f7615-ram.itb", "f7615-kernel.itb", "f7615-root.squashfs", "SHA256SUMS")
EPOCH = "1792990661"
FLASH_ROOT_LIMIT = 0x500000


def read_kit(kit):
    manifest = {}
    for line in (kit / "components.sha256").read_text(encoding="ascii").splitlines():
        checksum, name = line.split(maxsplit=1)
        if name not in COMPONENTS or name in manifest:
            raise ValueError("invalid image kit checksum manifest")
        manifest[name] = checksum
    if set(manifest) != set(COMPONENTS):
        raise ValueError("incomplete image kit")

    for name, expected in manifest.items():
        actual = hashlib.sha256((kit / name).read_bytes()).hexdigest()
        if actual != expected:
            raise ValueError(f"checksum mismatch for {name}")
    kernel = gzip.decompress((kit / COMPONENTS[0]).read_bytes())
    fdt = (kit / COMPONENTS[1]).read_bytes()
    if kernel.count(MICROCODE_PLACEHOLDER) != 1 or fdt.count(EEPROM_PLACEHOLDER) != 1:
        raise ValueError("missing or duplicate slot in the image kit")
    return kernel, fdt


def personalize(kit, kernel, fdt, eeprom, microcode, destination):
    destination = destination.resolve()
    if destination.exists():
        raise ValueError(f"output already exists: {destination}")
    destination.parent.mkdir(parents=True, exist_ok=True)
    env = {**os.environ, "LC_ALL": "C", "SOURCE_DATE_EPOCH": EPOCH}
    with tempfile.TemporaryDirectory(dir=destination.parent, prefix=".f7615-kit.") as temporary:
        work = Path(temporary)
        out = work / "f7615-woe-nand"
        out.mkdir()

        kernel = replace_once(kernel, MICROCODE_PLACEHOLDER, microcode)
        with (out / "Image.gz").open("wb") as compressed:
            subprocess.run(["gzip", "-9nc"], input=kernel, stdout=compressed, env=env, check=True)
        (out / "f7615.dtb").write_bytes(replace_once(fdt, EEPROM_PLACEHOLDER, eeprom))
        microcode_file = work / "mcode_mtk.bin"
        microcode_file.write_bytes(microcode)
        root = out / "f7615-root.squashfs"
        subprocess.run(
            [
                "fakeroot", "bash", "-euo", "pipefail", "-c",
                'unsquashfs -no-progress -processors 2 -d "$1" "$2" >/dev/null\n'
                'install -D -m 0644 "$3" "$1/lib/firmware/zte/zx279133/mcode_mtk.bin"\n'
                'mksquashfs "$1" "$4" -noappend -comp xz -b 256K -processors 4 -no-progress >/dev/null',
                "assemble-rootfs", str(work / "root"), str(kit / COMPONENTS[2]), str(microcode_file), str(root),
            ],
            env=env, check=True,
        )
        if root.stat().st_size > FLASH_ROOT_LIMIT:
            raise ValueError("root filesystem exceeds the reference NAND layout")
        runtime = kit / "runtime"
        subprocess.run(["bash", str(runtime / "compose-kernel-fit.sh"), str(out)], env=env, check=True)
        subprocess.run(
            ["bash", str(runtime / "compose-ram.sh")],
            env={**env, "F7615_BUILD_ROOT": str(work)}, check=True,
        )
        destination.mkdir(mode=0o700)
        for artifact in ARTIFACTS:
            (out / artifact).rename(destination / artifact)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--kit", type=Path, default=Path(__file__).resolve().parent)
    parser.add_argument("--verify-kit", action="store_true", help="check public components without board data")
    parser.add_argument("--eeprom", type=Path, help="local EEPROM or the OEM /wlan/caldata file")
    parser.add_argument("--microcode", type=Path, help="matching OEM mcode_mtk.bin")
    parser.add_argument("--output", type=Path, help="new output directory")
    args = parser.parse_args()
    if not args.verify_kit and not all((args.eeprom, args.microcode, args.output)):
        parser.error("--eeprom, --microcode and --output are required")
    try:
        kit = args.kit.resolve()
        kernel, fdt = read_kit(kit)
        if args.verify_kit:
            print("Verified public image kit checksums and both input slots")
            return
        eeprom = extract_eeprom(args.eeprom.read_bytes())
        microcode = read_microcode(args.microcode)
        personalize(kit, kernel, fdt, eeprom, microcode, args.output)
        print(f"Images created in {args.output}")
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        parser.exit(1, f"{exc}\n")


if __name__ == "__main__":
    main()
