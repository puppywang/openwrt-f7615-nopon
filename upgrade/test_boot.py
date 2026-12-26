#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Replay the generated boot plan on an in-memory copy of the board's slot."""
from pathlib import Path
import json
import sys
import hashlib
import zlib
import shlex
from package import A, B, FIT, ROOT, BLOCK, MARKERS, table

BASE = 0x1700000
EMPTY = b"\xff" * BLOCK
OFF = [x[1]-BASE for x in MARKERS]
OK = dict(zip("AB", OFF[1:]))


def record(slot):
    return (slot.encode() * 2048).ljust(BLOCK, b"\xff")


def put(flash, start, val):
    assert 0 <= start <= len(flash) - len(val)
    flash[start:start+len(val)] = val


def boot(rom, plan, payload, broken=None, erase_ok=True):
    ram, mode, current = {}, "", ""
    for group in plan["bootcmd"].split("; "):
        op, *keys = shlex.split(group)
        assert op == "run"
        if len(keys) == 1 and keys[0].startswith("ab_path"):
            op, *keys = shlex.split(plan[keys[0]])
            assert op == "run"
        for name in keys:
            if name == "f25_load":
                return "legacy"
            args = plan[name].split()
            if args[:3] == ["mtd", "read", "kernel1"]:
                dest, offset, length = map(lambda s: int(s, 16), args[3:])
                ram[dest] = memoryview(rom)[offset:offset+length].tobytes()
            elif args[:3] == ["mtd", "erase", "kernel1"]:
                assert int(args[3], 16) == OFF[0] and int(args[4], 16) == BLOCK
                if erase_ok:
                    put(rom, OFF[0], EMPTY)
            elif args[:2] == ["crc32", "-v"]:
                buf = ram[int(args[2], 16)]
                assert len(buf) == int(args[3], 16)
                if zlib.crc32(buf) != int(args[4], 16): break
            elif args[:2] == ["setenv", "bootargs"]:
                assert "root=/dev/mtdblock6" in args and "f76.layout=ab1" in args
                current, mode = args[-2].split("=")[1], args[-1].split("=")[1]
            elif args[0] == "bootm":
                assert args[1] == "0x88000000#f76-" + current
                if current == broken: break
                # Model successful load, independently check both complete windows.
                assert ram[0x88000000] == payload[:FIT]
                r = (A if current == "A" else B)[0] - BASE
                assert rom[r:r+ROOT] == payload[FIT:FIT+ROOT]
                return current + " " + mode
            else:
                raise ValueError(args)
    raise AssertionError("unexpected fallthrough")


def main(folder, slot=None):
    plan = json.loads((folder / "boot-plan.json").read_text())
    blob = (folder / "f7615-ab1.bin").read_bytes()
    payload = blob[:FIT+ROOT]
    meta = json.loads((folder / "metadata.json").read_text())
    assert hashlib.sha256(payload).hexdigest() == meta["payload"]
    original = slot or bytes([0x53]) * 0x3000000
    assert len(original) == 0x3000000
    for name, current, nxt in (("A", A, B), ("B", B, A)):
        flash = bytearray(original)
        other = "B" if name == "A" else "A"
        for mark in OFF:
            if slot is not None: assert flash[mark:mark+BLOCK] == EMPTY
            put(flash, mark, EMPTY)
        regions = sorted((off,off+size) for _,off,size,_ in table(name))
        assert all(x[1] <= y[0] for x,y in zip(regions, regions[1:]))
        for root, fit in (current, nxt):
            put(flash, root - BASE, payload[FIT:])
            put(flash, fit - BASE, payload[:FIT])
        put(flash, OK[name], record(name))
        assert boot(flash, plan, payload) == name+" stable"
        for n in (1, 511, 2047):
            put(flash, OFF[0], record(other)[:n].ljust(BLOCK,b"\xff"))
            assert boot(flash, plan, payload) == name+" stable"
        put(flash, OFF[0], record(other))
        assert boot(flash, plan, payload, erase_ok=False) == name+" stable"
        assert boot(flash, plan, payload, broken=other) == name+" stable"
        assert boot(flash, plan, payload) == name+" stable"
        put(flash, OFF[0], record(other))
        assert boot(flash, plan, payload) == other+" trial"
        assert boot(flash, plan, payload) == name+" stable"
        put(flash, OFF[0], record(other))
        assert boot(flash, plan, payload) == other+" trial"
        put(flash, OK[other], record(other))
        assert boot(flash, plan, payload) in ("A stable", "B stable")
        put(flash, OK[name], EMPTY)
        assert boot(flash, plan, payload) == other+" stable"
        assert flash[:0xa40000] == original[:0xa40000]
        assert flash[0x2000000:0x2840000] == original[0x2000000:0x2840000]
        print(name, "->",other, "loader model PASS, transient/failed/confirmed trial and previous boot windows")


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("run without -O")
    main(Path(sys.argv[1]))
