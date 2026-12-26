#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Assemble a board-personalized two-configuration FIT, never a whole-slot dump."""
from pathlib import Path
from hashlib import sha256
import subprocess as sp
import gzip
import json
import shutil
import sys
import zlib

FIT, ROOT, BLOCK = 0x640000, 0x500000, 0x20000
PARTS = "/soc/spi@10d0f000/flash@0/partitions"
CAL = "/soc/pcie@1f400000/pcie@0,0/wifi@0,0"
ARGS = ("console=ttyAMA0,115200n8 earlycon=zteuart,mmio,0x10d0d000 clk_ignore_unused "
        "root=/dev/mtdblock6 rootfstype=squashfs ro rootwait ubi.mtd=plugin_data panic=10")
FIXED = [
    ("u-boot", 0, 0x300000), ("others", 0x300000, 0x200000),
    ("parameter tags", 0x500000, 0x200000), ("wlan", 0x700000, 0x200000),
    ("usercfg", 0x900000, 0x800000), ("preplugin", 0x1100000, 0x600000),
    ("openwrt-root", 0x2140000, ROOT), ("kernel2", 0x4700000, 0x3000000),
    ("framework", 0x7700000, 0x1000000), ("framework1", 0x8700000, 0x1000000),
    ("plugin_data", 0x9700000, 0x6800000)
]
A, B = (0x2140000, 0x3f40000), (0x2700000, 0x2c00000)
MARKERS = [("f76-trial", 0x4580000, BLOCK), ("f76-ok-a", 0x45c0000, BLOCK),
           ("f76-ok-b", 0x4600000, BLOCK)]


def require(check, error):
    if not check:
        raise ValueError(error)


def run(*argv):
    return sp.check_output(argv).decode().strip()


def partitions(dt):
    nodes = run("fdtget", "-l", dt, PARTS).splitlines()
    result = []
    for n in nodes:
        path = PARTS + "/" + n
        label = run("fdtget", "-t", "s", dt, path, "label")
        off, size = [int(x, 16) for x in run("fdtget", "-t", "x", dt, path, "reg").split()]
        props = run("fdtget", "-p", dt, path).splitlines()
        require(n == f"partition@{off:x}" and set(props) <= {"label", "reg", "read-only"}, path)
        result.append((label, off, size, "read-only" in props))
    return result


def table(slot):
    active, other = (A, B) if slot == "A" else (B, A)
    rows = list(FIXED)
    rows[6] = ("openwrt-root", active[0], ROOT)
    rows += [("f76-current-fit", active[1], FIT), ("f76-next-root", other[0], ROOT),
             ("f76-next-fit", other[1], FIT)] + MARKERS
    return [(*row, i < 12 and i != 10) for i, row in enumerate(rows)]


def dtb(base, slot):
    result = Path(f"{slot}.dtb")
    shutil.copyfile(base, result)
    for _, off, _ in FIXED:
        run("fdtput", "-r", result, PARTS + f"/partition@{off:x}")
    for label, off, size, ro in reversed(table(slot)):
        path = PARTS + f"/partition@{off:x}"
        run("fdtput", "-c", result, path)
        run("fdtput", "-t", "s", result, path, "label", label)
        run("fdtput", "-t", "x", result, path, "reg", hex(off), hex(size))
        if ro:
            run("fdtput", "-t", "bx", result, path, "read-only")
    require(partitions(result) == table(slot), "partition order mismatch")
    # ab1 arguments can only come from the validated U-Boot selector.
    require(run("fdtget", "-t", "s", result, "/chosen", "bootargs") == ARGS, "bootargs")


def boot_plan(folder=Path("out")):
    # Each subcommand has its own variable. The stock parser stops run on error.
    env = {}
    addr = "0x90000000"
    def read(off, length=BLOCK, ram=addr):
        return f"mtd read kernel1 {ram} {off - 0x1700000:#x} {length:#x}"
    def crc(data):
        return f"crc32 -v {addr} {len(data):#x} {zlib.crc32(data):08x}"
    erased = b"\xff" * BLOCK
    env["ab_trial"] = read(MARKERS[0][1])
    env["ab_consume"] = "mtd erase kernel1 0x2e80000 0x20000"
    env["ab_blank"] = crc(erased)
    choices = []
    for slot, (_, fit), (_, mark, _) in zip("AB", (A, B), MARKERS[1:]):
        token = (slot.encode() * 2048).ljust(BLOCK, b"\xff")
        (folder / f"marker-{slot}.bin").write_bytes(token)
        env["ab_check" + slot] = crc(token)
        env["ab_ok" + slot] = read(mark)
        env["ab_load" + slot] = read(fit, FIT, "0x88000000")
        env["ab_start" + slot] = f"bootm 0x88000000#f76-{slot}"
        for mode in ("trial", "stable"):
            env[f"ab_{mode}{slot}"] = f"setenv bootargs {ARGS} f76.layout=ab1 f76.slot={slot} f76.boot={mode}"
        choices.append(f"run ab_trial ab_check{slot} ab_consume ab_trial ab_blank ab_load{slot} ab_trial{slot} ab_start{slot}")
    for slot in "AB":
        choices.append(f"run ab_ok{slot} ab_check{slot} ab_load{slot} ab_stable{slot} ab_start{slot}")
    # Short command lines for the vendor parser. Keep the old CRC-checked fallback.
    for i, command in enumerate(choices):
        env[f"ab_path{i}"] = command
    stages = [f"run ab_path{i}" for i in range(len(choices))]
    env["bootcmd"] = "; ".join(stages + ["run f25_load f25_check f25_args f25_start", "run f25_previous"])
    require(max(len(f"setenv {k} '{v}'") for k, v in env.items()) < 256, "monitor command length")
    (folder / "boot-plan.json").write_text(json.dumps(env, indent=2) + "\n")


def build(src, key):
    base = src / "f7615.dtb"
    require(partitions(base) == [(*r, i != 10) for i, r in enumerate(FIXED)], "unexpected base DT")
    require(run("fdtget", "-t", "s", base, "/", "compatible") == "zte,f7615uv3b zte,zx279133", "board")
    cal = bytes(int(b, 16) for b in run("fdtget", "-t", "bx", base, CAL, "mediatek,eeprom-data").split())
    require(len(cal) == 4096 and cal[:2] == b"\x16\x79" and not cal[0x19a], "not a personalized EEPROM")
    kernel = (src / "Image.gz").read_bytes()
    image = gzip.decompress(kernel)
    require(image[56:60] == b"ARM\x64" and len(image) < 0x1e00000, "unexpected arm64 Image")
    require(b"Linux version 6.18.38-f7615+" in image, "kernel ABI outside ab1")
    Path("Image.gz").write_bytes(kernel)
    for slot in "AB":
        dtb(base, slot)
    template = Path(__file__).with_name("ab1.its")
    shutil.copyfile(template, "ab1.its")
    run("mkimage", "-f", "ab1.its", "out/ab1-kernel.itb")
    root = Path("out/ab1-root.squashfs").read_bytes()
    fit = Path("out/ab1-kernel.itb").read_bytes()
    require(root[:4] == b"hsqs" and len(root) <= ROOT and len(fit) <= FIT, "slot overflow")
    payload = fit.ljust(FIT, b"\xff") + root.ljust(ROOT, b"\xff")
    package = Path("out/f7615-ab1.bin")
    package.write_bytes(payload)
    meta = {"metadata_version": "1.1", "compat_version": "1.0", "supported_devices": ["zte,f7615uv3b"],
            "profile": "zte,f7615uv3b-ab1-25.12", "eeprom": sha256(cal).hexdigest(),
            "payload": sha256(payload).hexdigest()}
    Path("out/metadata.json").write_text(json.dumps(meta, indent=2) + "\n")
    run("fwtool", "-I", "out/metadata.json", package)
    run("usign", "-S", "-s", key + ".sec", "-m", package, "-x", "sig")
    run("usign", "-V", "-p", key + ".pub", "-m", package, "-x", "sig")
    run("fwtool", "-S", "sig", package)
    boot_plan()


if __name__ == "__main__":
    build(Path(sys.argv[1]), sys.argv[2])
