#!/usr/bin/env python3
"""Check the F7615 PPU TCP control branch encoded in the shipped patch."""
from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[1]
PATCH = ROOT / "owrt/mainline/runtime/zx279133-f7615-woe-integrated.patch"
SOURCE = PATCH.read_text(encoding="utf-8")
TABLE = SOURCE.split("u64 f7615_direct_dispatch[] = {", 1)[1].split("+};", 1)[0]
PROGRAM = dict(enumerate((int(x, 16) for x in re.findall(r"^\+\s*(0x[0-9a-f]+)ULL,", TABLE, re.M)), 6144))


def dispatch(proto, flags):
    """Execute the guarded IPv4 path after the checks for EtherType, IHL and fragments."""
    regs = {3: 0, 4: proto}
    frame = {21: 0, 47: flags}
    pc = 6159
    pending = None
    for _ in range(16):
        if pc in (538, 6161, 6176):
            return pc, regs[3]
        word = PROGRAM[pc]
        pc += 1
        load = None
        if word == 0:
            pass
        elif word >> 52 == 0x070:
            if word & ~((0x3f << 46) | (0x3ff << 17)) != 0x0700000008000520:
                raise AssertionError("unexpected frame load")
            load = ((word >> 46) & 63, frame[(word >> 17) & 1023])
        elif word >> 48 == 0x0290:
            if (word >> 10) & 7 not in (0, 1):
                raise AssertionError("expected b.eq or b.ne")
            mask = (1 << ((word & 31) + 1)) - 1
            src = (word >> 30) & 0x7ff
            actual = (regs[src // 32] >> (src % 32)) & mask
            literal = (((word >> 19) & 0x7ff) << 5) | ((word >> 5) & 31)
            equal = actual == literal
            if equal != bool(word & (1 << 10)):
                pc = (((word >> 41) & 127) << 6) | ((word >> 13) & 63)
        elif word >> 48 == 0x0108:
            if ((word >> 31) & 0xffff) != pc or word & 0x7fff != 0x520:
                raise AssertionError("unexpected unconditional branch")
            pc = (word >> 15) & 0xffff
        else:
            raise AssertionError(f"unexpected instruction {word:016x}")
        if pending:
            regs[pending[0]] = pending[1]
        pending = load
    raise AssertionError("dispatch did not terminate")


class ControlTest(unittest.TestCase):
    def test_layout(self):
        self.assertEqual(len(PROGRAM) % 4, 0)
        self.assertEqual(max(PROGRAM), 6175)
        self.assertEqual(PROGRAM[6161], 0x0150d00000000522)
        self.assertEqual(PROGRAM[6165], 0x00180001c0800004)

    def test_control_prologue(self):
        # Returning directly to 538 can hit the same offloaded tuple again.
        self.assertIn("#define F7615_CONTROL_PC 6176", SOURCE)
        self.assertIn("#define F7615_CONTROL_END 6204", SOURCE)
        helper = SOURCE.split("static int f7615_tcp_control_program(", 1)[1].split("\n+}", 1)[0]
        self.assertIn("i < 28; i += 4", helper)
        self.assertIn("pc = 538 + i + j", helper)
        self.assertIn("get_unaligned_be64(fw->data + 16 + pc * 8)", helper)
        overrides = re.findall(r"if \(pc == (\d+)\)\s*\+\s*words\[j\] = (0x[0-9a-f]+)ULL", helper)
        self.assertEqual([int(pc) for pc, _ in overrides], [555, 565])
        self.assertEqual(int(overrides[0][1], 16), 0x0102aa0002000520)  # r10[21] = 1
        branch = int(overrides[1][1], 16)
        self.assertEqual(branch, (0x0108 << 48) | (6204 << 31) | (565 << 15) | 0x520)
        self.assertIn("ret = f7615_tcp_control_program(eth, fw);", SOURCE)

    def test_flags(self):
        for flags in range(256):
            pc, scratch = dispatch(6, flags)
            if flags & 7:
                self.assertEqual(pc, 6176, hex(flags))
            else:
                self.assertEqual((pc, scratch), (6161, 0), hex(flags))
            self.assertEqual(dispatch(17, flags), (6161, 0))

    def test_other_protocols(self):
        for proto in set(range(256)) - {6, 17}:
            self.assertEqual(dispatch(proto, 0)[0], 538, proto)


if __name__ == "__main__":
    unittest.main()
