#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
export LC_ALL=C SOURCE_DATE_EPOCH=1792990661

src=$(cd "$(dirname "$0")" && pwd)
out=${F7615_BUILD_ROOT:?Set F7615_BUILD_ROOT}/f7615-woe-nand
parts=/soc/spi@10d0f000/flash@0/partitions
tmp=$(mktemp -d "$out/.ram-image.XXXXXXXX")
trap 'rm -r -- "$tmp"' EXIT

cp "$out/f7615.dtb" "$tmp/f7615.dtb"
mapfile -t partitions < <(fdtget -l "$tmp/f7615.dtb" "$parts")
[[ ${#partitions[@]} -ge 11 ]]
for part in "${partitions[@]}"; do
	fdtput -t bx "$tmp/f7615.dtb" "$parts/$part" read-only
	fdtget "$tmp/f7615.dtb" "$parts/$part" read-only >/dev/null
done
fdtput -t s "$tmp/f7615.dtb" /chosen bootargs \
	'console=ttyAMA0,115200n8 earlycon=zteuart,mmio,0x10d0d000 clk_ignore_unused rdinit=/sbin/init panic=10'

export out tmp
fakeroot bash -euo pipefail <<'ROOT'
unsquashfs -no-progress -d "$tmp/root" "$out/f7615-root.squashfs" >/dev/null
cd "$tmp/root"
rm -- lib/preinit/79_f7615_nand_overlay
if [[ -e dev/console ]]; then
	test -c dev/console
else
	mkdir -p dev
	mknod -m 0600 dev/console c 5 1
fi
rm -f -- etc/rc.d/S??dropbear
cat >etc/uci-defaults/99-f7615-ram-isolation <<'DEFAULTS'
#!/bin/sh
uci set dhcp.lan.ignore=1
uci commit dhcp
DEFAULTS
chmod 0755 etc/uci-defaults/99-f7615-ram-isolation
find . -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
find . -print0 | sort -z | cpio --null -o -H newc --reproducible --quiet | gzip -9n >"$tmp/root.cpio.gz"
ROOT
cp "$src/image.its" "$tmp/image.its"
ln -s "$out/Image.gz" "$tmp/Image.gz"
mkimage -f "$tmp/image.its" "$tmp/f7615-ram.itb" >/dev/null
[[ $(fdtget -t s "$tmp/f7615-ram.itb" /configurations default) == f7615-runtime ]]
mv "$tmp/f7615-ram.itb" "$out/f7615-ram.itb"
cd "$out"
sha256sum f7615-ram.itb f7615-kernel.itb f7615-root.squashfs >SHA256SUMS
cat SHA256SUMS
