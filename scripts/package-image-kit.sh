#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
export LC_ALL=C

repo=$(cd "$(dirname "$0")/.." && pwd)
base=${F7615_BUILD_ROOT:?Set F7615_BUILD_ROOT}
out=$base/f7615-woe-nand
work=$(mktemp -d "$base/.package-kit.XXXXXXXX")
trap 'rm -r -- "$work"' EXIT
kit=$work/f7615uv3b-image-kit
mkdir -p "$kit/runtime" "$base/dist"

cp "$out/Image.gz" "$kit/Image.gz.template"
cp "$out/f7615.dtb" "$kit/f7615.dtb.template"
cp "$out/f7615-root.squashfs" "$kit/"
cp "$repo/scripts/"{personalize.py,image_inputs.py} "$kit/"
cp "$repo/owrt/mainline/runtime/"{compose-kernel-fit.sh,compose-ram.sh,image.its,nand.its} "$kit/runtime/"
cp "$repo/docs/download.md" "$kit/README.md"
cp "$repo/docs/boot.md" "$kit/"
cp "$repo/"{COPYING,NOTICE.md} "$kit/"
(
	cd "$kit"
	sha256sum Image.gz.template f7615.dtb.template f7615-root.squashfs >components.sha256
)
PYTHONDONTWRITEBYTECODE=1 python3 "$kit/personalize.py" --verify-kit
if unsquashfs -ll "$kit/f7615-root.squashfs" | grep 'lib/firmware/zte/zx279133/mcode_mtk.bin'; then
	printf 'OEM microcode must be absent from the public root filesystem\n' >&2
	exit 1
fi

name=f7615uv3b-image-kit.tar.zst
tar --sort=name --mtime=@1792990661 --owner=0 --group=0 --numeric-owner \
	-C "$work" -cf - f7615uv3b-image-kit | zstd -q -T2 -9 -o "$work/$name"
mv "$work/$name" "$base/dist/$name"
(
	cd "$base/dist"
	sha256sum "$name" >"$name.sha256"
	sha256sum -c "$name.sha256"
)
