#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C SOURCE_DATE_EPOCH=1792990661
src=$(cd "$(dirname "$0")" && pwd)
base=${F7615_BUILD_ROOT:-$HOME/f7615-mainline}
out=$base/f7615-nand
if [[ ${F7615_WOE_INTEGRATED:-0} == 1 ]]; then
	out=$base/f7615-woe-nand
	test -s "$out/kbuild/drivers/net/ethernet/zte/zx279133-woe.o"
fi
inputs=$base/runtime-input
target=$inputs/openwrt-imagebuilder-25.12.6-armsr-armv8.Linux-x86_64/bin/targets/armsr/armv8
archive=$target/openwrt-25.12.6-armsr-armv8-generic-rootfs.tar.gz
regdb=$(find "$inputs/signed-regdb" -name regulatory.db -type f -print -quit)
printf '%s  %s\n' \
	2fb33ca0074db573e05ef7dd50bb45b63c0ff98b7e852e1105ebad536fae8e6b "$regdb" \
	c941c08f51c93e46722293b85631604c3740d86c3de0c75f79aef50d2e919179 "$regdb.p7s" | sha256sum -c -
export F7615_IMAGE_KIT=${F7615_IMAGE_KIT:-0}
if [[ $F7615_IMAGE_KIT != 1 ]]; then
	printf '%s  %s\n' af2b2dc17ceb4e1abfbaf15a575d8bb37c15dc79598969cf9b9fd99b143ce3cf \
		"$inputs/f7615-mcode-mtk.bin" | sha256sum -c -
fi
cd "$out"
for option in MTD_BLOCK MTD_UBI UBIFS_FS OVERLAY_FS SQUASHFS SQUASHFS_XZ ZTE_ZX279133_ETH; do
	grep -qx "CONFIG_${option}=y" kbuild/.config
done
grep -q '^ip-full ' "$target/openwrt-25.12.6-armsr-armv8-generic.manifest"
tmp=$(mktemp -d "$out/.nand-root.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/tree"
if [[ ${F7615_GIGE_PORTS:-0} == 1 ]]; then
	test -s "$out/kbuild/drivers/net/ethernet/zte/zx279133-f7615-smac.o"
	grep -Eq "^[[:space:]]*option device 'eth0'$" "$src/nand-network"
	sed "s/^\([[:space:]]*option device \)'eth0'$/\1'br-lan'/" "$src/nand-network" >"$tmp/network"
	cat >>"$tmp/network" <<'BRIDGE'

config device 'lan_bridge'
	option name 'br-lan'
	option type 'bridge'
	option bridge_empty '1'
	list ports 'eth0'
	list ports 'lan1'
	list ports 'lan2'
	list ports 'lan3'
BRIDGE
else
	cp "$src/nand-network" "$tmp/network"
fi
export src inputs regdb tmp archive out F7615_GIGE_PORTS F7615_WOE_INTEGRATED
fakeroot bash -e -u <<'ROOT'
cd "$tmp/tree"
tar --xattrs -xzf "$archive" --exclude='./lib/modules/6.12.*'
sh "$src/fix-sta-psk.sh" usr/share/ucode/wifi/supplicant.uc
if [[ $F7615_IMAGE_KIT != 1 ]]; then
	install -D -m 0644 "$inputs/f7615-mcode-mtk.bin" lib/firmware/zte/zx279133/mcode_mtk.bin
fi
install -m 0644 "$regdb" "$regdb.p7s" lib/firmware/
install -m 0644 "$tmp/network" etc/config/network
# The 64-bit kernel otherwise derives a 3072-entry limit on this board.
# OpenWrt reads /etc/sysctl.conf last, preserving user overrides.
printf '%s\n' 'net.netfilter.nf_conntrack_max=16384' | install -m 0644 /dev/stdin etc/sysctl.d/90-f7615-conntrack.conf
if [[ ${F7615_WOE_INTEGRATED:-0} == 1 ]]; then
	accel="$src/luci-f7615-accel"
	cp -R "$accel/usr" "$accel/www" .
	install -d usr/lib/lua/luci/i18n
	"${F7615_PO2LMO:?Set F7615_PO2LMO to the LuCI po2lmo executable}" \
		"$accel/po/zh_Hans/f7615-accel.po" usr/lib/lua/luci/i18n/f7615-accel.zh-cn.lmo
	release=$(cat "$out/kbuild/include/config/kernel.release")
	install -D -m 0644 "$out/kbuild/net/netfilter/nf_conntrack_netlink.ko" \
		"lib/modules/$release/nf_conntrack_netlink.ko"
	mkdir -p etc/modules.d
	printf '%s\n' nf_conntrack_netlink >etc/modules.d/25-f7615-conntrack-netlink
fi
if [[ ${F7615_GIGE_PORTS:-0} == 1 ]]; then
	install -D -m 0755 "$src/04-f7615-lan-ports" etc/board.d/04-f7615-lan-ports
	install -D -m 0755 "$src/95-f7615-four-lan" etc/uci-defaults/95-f7615-four-lan
fi
install -m 0644 "$src/79_f7615_nand_overlay" lib/preinit/79_f7615_nand_overlay
mkdir -p rom overlay mnt
printf '%s\n' '#!/bin/sh' 'echo "Use the F7615 board-specific NAND update and readback procedure" >&2' 'exit 1' >sbin/sysupgrade
chmod 0755 sbin/sysupgrade
awk -v wan="'wan'" -v wwan="'wwan'" '
	{ print }
	$1 == "list" && $2 == "network" && $3 == wan {
		print "\tlist network " wwan
		found++
	}
	END { if (found != 1) exit 1 }
' etc/config/firewall > "$tmp/firewall"
cat "$tmp/firewall" >etc/config/firewall
mksquashfs . "$tmp/root.squashfs" -noappend -comp xz -b 256K -processors 4 -no-progress >/dev/null
ROOT
[[ $(stat -c %s "$tmp/root.squashfs") -le $((0x500000)) ]]
parts=/soc/spi@10d0f000/flash@0/partitions
mapfile -t part_order < <(fdtget -l "$out/f7615.dtb" "$parts")
[[ ${part_order[6]} == partition@2140000 && ${part_order[10]} == partition@9700000 ]]
rootpath=$parts/${part_order[6]}
[[ $(fdtget -t x "$out/f7615.dtb" "$rootpath" reg) == '2140000 500000' ]]
[[ $(fdtget "$out/f7615.dtb" "$rootpath" label) == openwrt-root ]]
[[ $(fdtget -t s "$out/f7615.dtb" /chosen bootargs) == *"root=/dev/mtdblock6 rootfstype=squashfs ro rootwait ubi.mtd=plugin_data"* ]]
unsquashfs -cat "$tmp/root.squashfs" etc/config/network | cmp - "$tmp/network"
unsquashfs -cat "$tmp/root.squashfs" etc/sysctl.d/90-f7615-conntrack.conf | grep -Fx 'net.netfilter.nf_conntrack_max=16384'
if [[ ${F7615_WOE_INTEGRATED:-0} == 1 ]]; then
	release=$(cat kbuild/include/config/kernel.release)
	unsquashfs -cat "$tmp/root.squashfs" "lib/modules/$release/nf_conntrack_netlink.ko" | cmp - kbuild/net/netfilter/nf_conntrack_netlink.ko
	unsquashfs -cat "$tmp/root.squashfs" etc/modules.d/25-f7615-conntrack-netlink | grep -Fx nf_conntrack_netlink
fi
if [[ ${F7615_GIGE_PORTS:-0} == 1 ]]; then
	unsquashfs -cat "$tmp/root.squashfs" etc/board.d/04-f7615-lan-ports | cmp - "$src/04-f7615-lan-ports"
	unsquashfs -cat "$tmp/root.squashfs" etc/uci-defaults/95-f7615-four-lan | cmp - "$src/95-f7615-four-lan"
fi
unsquashfs -cat "$tmp/root.squashfs" lib/preinit/79_f7615_nand_overlay | cmp - "$src/79_f7615_nand_overlay"
mv "$tmp/root.squashfs" f7615-root.squashfs
if [[ $F7615_IMAGE_KIT != 1 ]]; then
	bash "$src/compose-kernel-fit.sh" "$out"
fi
