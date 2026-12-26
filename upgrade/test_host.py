#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Run the ab1 writer and boot tests with a disposable, non-bootable fixture."""
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

from package import BLOCK, FIT, ROOT, boot_plan
from test_boot import main as run_boot_tests, record


def main():
    if not __debug__:
        raise SystemExit("run without -O")
    src = Path(__file__).resolve().parent
    cc = ["gcc", "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror", str(src / "slots.c")]
    # Compile-check the real MTD backend. Only execute the in-memory backend.
    subprocess.run(cc + ["-fsyntax-only"], check=True)
    for script in ("sbin/sysupgrade", "usr/sbin/f7615-upgrade", "etc/init.d/f7615-trial",
                   "lib/upgrade/platform.sh"):
        subprocess.run(["sh", "-n", src / "files" / script], check=True)
    subprocess.run(["bash", "-n", src / "build.sh"], check=True)
    with tempfile.TemporaryDirectory(prefix="f7615-ab1-test-") as tmp:
        folder = Path(tmp)
        boot_plan(folder)
        for slot in "AB":
            assert (folder / f"marker-{slot}.bin").read_bytes() == record(slot)
        # Fill both windows with distinct bytes and leave a blank eraseblock
        # in the root to exercise the writer's skip-erased-block path.
        payload = (b"\xd0\x0d\xfe\xed".ljust(FIT, b"K") +
                   b"hsqs".ljust(ROOT - BLOCK, b"R").ljust(ROOT, b"\xff"))
        image = folder / "f7615-ab1.bin"
        image.write_bytes(payload)
        meta = {"payload": hashlib.sha256(payload).hexdigest()}
        (folder / "metadata.json").write_text(json.dumps(meta))
        run_boot_tests(folder)
        simulator = folder / "test-slots"
        subprocess.run(cc + ["-DSIMULATOR", "-o", simulator], check=True)
        result = subprocess.run([simulator, image], stderr=subprocess.PIPE, text=True)
        if result.returncode:
            raise SystemExit(result.stderr or f"simulator exited with {result.returncode}")


if __name__ == "__main__":
    main()
