#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
export SOURCE_DATE_EPOCH=1792990661

src=$(cd "$(dirname "$0")" && pwd)
out=$(cd "${1:?Provide the component directory}" && pwd)
work=$(mktemp -d "$out/.kernel-fit.XXXXXXXX")
trap 'rm -r -- "$work"' EXIT
ln -s "$out/Image.gz" "$work/Image.gz"
ln -s "$out/f7615.dtb" "$work/f7615.dtb"
cp "$src/nand.its" "$work/kernel.its"
mkimage -f "$work/kernel.its" "$work/f7615-kernel.itb" >/dev/null
[[ $(stat -c %s "$work/f7615-kernel.itb") -le $((0x3000000-0x2840000)) ]]
[[ $(fdtget -t s "$work/f7615-kernel.itb" /configurations default) == f7615-nand ]]
mv "$work/f7615-kernel.itb" "$out/f7615-kernel.itb"
