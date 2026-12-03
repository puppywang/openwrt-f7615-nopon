#!/usr/bin/env bash
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
base=${F7615_BUILD_ROOT:-$HOME/f7615-mainline}
kernel=$base/linux-mainline-zte-zxslc-sr1010
board_inputs=${F7615_BOARD_INPUTS:-$base/runtime-input}
out=$base/f7615-runtime
board_dts=$src/zx279133-f7615uv3b-runtime.dts
export ARCH=arm64 LC_ALL=C
export CROSS_COMPILE=${CROSS_COMPILE:-aarch64-linux-gnu-}
if [[ -n ${STAGING_DIR:-} ]]; then
	export PATH="$PATH:$STAGING_DIR/host/bin"
fi
export KBUILD_BUILD_VERSION=1 KBUILD_BUILD_USER=f7615 KBUILD_BUILD_HOST=builder
export SOURCE_DATE_EPOCH=1792990661 KBUILD_BUILD_TIMESTAMP="Mon Oct 26 03:37:41 UTC 2026"
[[ $(git -C "$kernel" rev-parse HEAD) == e1efdeed1398eeb9e6b950a757ae9d6f7293736d ]]
git -C "$kernel" diff --quiet HEAD --
if [[ ${F7615_PCIE:-0} == 1 ]]; then
	out=$base/f7615-pcie
	port=$base/linux-f7615-pcie
	if [[ ${F7615_WOE_INTEGRATED:-0} == 1 ]]; then
		[[ ${F7615_GIGE_PORTS:-0} == 1 && ${F7615_WOE_TXFREE:-0} == 1 &&
		   ${F7615_WIFI_OFFLOAD:-0} == 1 && ${F7615_NAND:-0} == 1 ]]
		port=$base/linux-f7615-woe
		exec {woe_build_lock}>"$base/.f7615-woe-build.lock"
		flock "$woe_build_lock"
	fi
	if [[ ! -e $port ]]; then
		git -C "$kernel" worktree add --quiet --detach "$port" HEAD
	fi
	[[ $(git -C "$port" rev-parse HEAD) == $(git -C "$kernel" rev-parse HEAD) ]]
	if [[ ${F7615_WOE_INTEGRATED:-0} == 1 ]]; then
		# Unapply the revision in this worktree, including when the input patch changed.
		woe_applied=$(git -C "$port" rev-parse --absolute-git-dir)/f7615-woe-applied.patch
		bridge_applied=$(git -C "$port" rev-parse --absolute-git-dir)/f7615-bridge-applied.patch
		if [[ -s $bridge_applied ]] && git -C "$port" apply --reverse --check "$bridge_applied" 2>/dev/null; then
			git -C "$port" apply --reverse "$bridge_applied"
		fi
		previous=$src/zx279133-f7615-woe-integrated.patch
		[[ ! -f $woe_applied ]] || previous=$woe_applied
		if git -C "$port" apply --reverse --check "$previous" 2>/dev/null; then
			git -C "$port" apply --reverse "$previous"
		elif [[ -f $woe_applied ]]; then
			# A previous run may have stopped after removing its integrated patch.
			git -C "$port" apply --check "$previous"
		fi
	fi
	if git -C "$port" apply --check "$src/zx279133-pcie.patch" 2>/dev/null; then
		git -C "$port" apply "$src/zx279133-pcie.patch"
	else
		git -C "$port" apply --reverse --check "$src/zx279133-pcie.patch"
	fi
	cp "$src/pcie-zx279133.c" "$port/drivers/pci/controller/dwc/"
	kernel=$port
	board_dts=$src/zx279133-f7615uv3b-pcie.dts
	if [[ ${F7615_IMAGE_KIT:-0} != 1 ]]; then
		python3 "$src/../../../scripts/extract-eeprom.py" "$board_inputs/f7615-mt7916-eeprom.bin"
	fi
fi
if [[ ${F7615_MDIO:-0} == 1 ]]; then
	[[ ${F7615_PCIE:-0} == 1 ]]
	board_dts=$src/zx279133-f7615uv3b-mdio.dts
fi
if [[ ${F7615_LAN_PHY:-0} == 1 ]]; then
	[[ ${F7615_MDIO:-0} == 1 ]]
	if git -C "$kernel" apply --check "$src/zx279133-uni-serdes.patch" 2>/dev/null; then
		git -C "$kernel" apply "$src/zx279133-uni-serdes.patch"
	else
		git -C "$kernel" apply --reverse --check "$src/zx279133-uni-serdes.patch"
	fi
	board_dts=$src/zx279133-f7615uv3b-lan-phy.dts
fi
if [[ ${F7615_LAN:-0} == 1 ]]; then
	[[ ${F7615_LAN_PHY:-0} == 1 ]]
	if git -C "$kernel" apply --check "$src/zx279133-f7615-mdio.patch" 2>/dev/null; then
		git -C "$kernel" apply "$src/zx279133-f7615-mdio.patch"
	else
		git -C "$kernel" apply --reverse --check "$src/zx279133-f7615-mdio.patch"
	fi
	if git -C "$kernel" apply --check "$src/zx279133-f7615-nppt.patch" 2>/dev/null; then
		git -C "$kernel" apply "$src/zx279133-f7615-nppt.patch"
	else
		git -C "$kernel" apply --reverse --check "$src/zx279133-f7615-nppt.patch"
	fi
	if git -C "$kernel" apply --check "$src/zx279133-f7615-uni4-modes.patch" 2>/dev/null; then
		git -C "$kernel" apply "$src/zx279133-f7615-uni4-modes.patch"
	else
		git -C "$kernel" apply --reverse --check "$src/zx279133-f7615-uni4-modes.patch"
	fi
	board_dts=$src/zx279133-f7615uv3b-lan.dts
fi
if [[ ${F7615_GIGE_PORTS:-0} == 1 ]]; then
	[[ ${F7615_LAN:-0} == 1 ]]
	if git -C "$kernel" apply --check "$src/zx279133-f7615-smac.patch" 2>/dev/null; then
		git -C "$kernel" apply "$src/zx279133-f7615-smac.patch"
	else
		git -C "$kernel" apply --reverse --check "$src/zx279133-f7615-smac.patch"
	fi
	cp "$src/zx279133-f7615-smac.c" "$kernel/drivers/net/ethernet/zte/"
fi
if [[ ${F7615_WIFI_OFFLOAD:-0} == 1 ]]; then
	[[ ${F7615_LAN:-0} == 1 ]]
fi
if [[ ${F7615_WOE_TXFREE:-0} == 1 ]]; then
	[[ ${F7615_PCIE:-0} == 1 ]]
	if git -C "$kernel" apply --check "$src/zx279133-f7615-mt7916-txfree.patch" 2>/dev/null; then
		git -C "$kernel" apply "$src/zx279133-f7615-mt7916-txfree.patch"
	else
		git -C "$kernel" apply --reverse --check "$src/zx279133-f7615-mt7916-txfree.patch"
	fi
fi
if [[ ${F7615_NAND:-0} == 1 ]]; then
	[[ ${F7615_LAN:-0} == 1 ]]
	out=$base/f7615-nand
	board_dts=$src/zx279133-f7615uv3b-nand.dts
fi
if [[ ${F7615_WOE_INTEGRATED:-0} == 1 ]]; then
	[[ ${F7615_PCIE:-0} == 1 ]]
	cp "$src/zx279133-f7615-woe-integrated.patch" "$woe_applied.tmp"
	mv "$woe_applied.tmp" "$woe_applied"
	git -C "$kernel" apply "$woe_applied"
	cp "$src/zx279133-f7615-bridge.patch" "$bridge_applied.tmp"
	git -C "$kernel" apply "$bridge_applied.tmp"
	mv "$bridge_applied.tmp" "$bridge_applied"
	out=$base/f7615-woe-nand
fi
mkdir -p "$out/kbuild"
cd "$out"
cat "$src/../p0/kernel.config" "$src/runtime.config" >requested.config
if [[ ${F7615_PCIE:-0} == 1 ]]; then
	echo CONFIG_PCIE_ZX279133=y >>requested.config
fi
if [[ ${F7615_MDIO:-0} == 1 ]]; then
	printf '%s\n' CONFIG_PHYLIB=y CONFIG_MDIO_ZX279133=y CONFIG_REALTEK_PHY=y \
		CONFIG_NFT_LIMIT=y CONFIG_NF_LOG_SYSLOG=y CONFIG_WATCHDOG_SYSFS=y CONFIG_DEBUG_FS=y >>requested.config
fi
if [[ ${F7615_LAN_PHY:-0} == 1 ]]; then
	printf '%s\n' CONFIG_PHY_ZX279133_UNI_SERDES=y CONFIG_PCS_XPCS=y >>requested.config
fi
kmake=(make -C "$kernel" O="$out/kbuild")
if [[ ${F7615_LAN:-0} == 1 ]]; then
	printf '%s\n' CONFIG_ETHERNET=y CONFIG_NET_VENDOR_ZTE=y CONFIG_PHY_ZX279133_PON_SERDES=y CONFIG_ZTE_ZX279133_ETH=y \
		CONFIG_NET_SCHED=y CONFIG_NET_CLS=y CONFIG_NET_CLS_ACT=y CONFIG_NET_CLS_FLOWER=y \
		CONFIG_XDP_SOCKETS=y CONFIG_PTP_1588_CLOCK=y CONFIG_NETFILTER_INGRESS=y CONFIG_NF_FLOW_TABLE=y >>requested.config
fi
if [[ ${F7615_WIFI_OFFLOAD:-0} == 1 ]]; then
	# Netfilter flowtable shared by software and integrated hardware offload.
	printf '%s\n' CONFIG_NF_FLOW_TABLE_INET=y CONFIG_NFT_FLOW_OFFLOAD=y >>requested.config
fi
if [[ ${F7615_WOE_INTEGRATED:-0} == 1 ]]; then
	# Userspace policy tools use conntrack to revoke existing offloaded flows.
	printf '%s\n' CONFIG_NET_SWITCHDEV=y CONFIG_NF_CT_NETLINK=m \
		'CONFIG_LOCALVERSION="-f7615"' >>requested.config
fi
if [[ ${F7615_GIGE_PORTS:-0} == 1 ]]; then
	# netifd sends IFLA_BR_VLAN_FILTERING even for a VLAN-unaware LAN.
	printf '%s\n' CONFIG_BRIDGE=y CONFIG_BRIDGE_VLAN_FILTERING=y CONFIG_VLAN_8021Q=y >>requested.config
fi
if [[ ${F7615_NAND:-0} == 1 ]]; then
	# SPI-NAND and the SFC FIFO poll at microsecond intervals.
	printf '%s\n' CONFIG_HIGH_RES_TIMERS=y CONFIG_MISC_FILESYSTEMS=y CONFIG_MTD_BLOCK=y CONFIG_MTD_UBI=y \
		CONFIG_UBIFS_FS=y CONFIG_UBIFS_FS_XATTR=y \
		CONFIG_UBIFS_FS_ZLIB=y CONFIG_UBIFS_FS_LZO=y CONFIG_UBIFS_FS_ZSTD=y CONFIG_OVERLAY_FS=y \
		CONFIG_SQUASHFS=y CONFIG_SQUASHFS_XZ=y CONFIG_SQUASHFS_XATTR=y CONFIG_BLK_DEV_LOOP=y CONFIG_VIRTIO_BLK=y >>requested.config
	# Built-in PCIe and cfg80211 can request firmware before SquashFS is mounted.
	inputs=$base/runtime-input
	firmware=$out/early-firmware
	archive=$inputs/openwrt-imagebuilder-25.12.6-armsr-armv8.Linux-x86_64/bin/targets/armsr/armv8/openwrt-25.12.6-armsr-armv8-generic-rootfs.tar.gz
	mkdir -p "$firmware/mediatek" "$firmware/zte/zx279133"
	for file in mt7916_rom_patch.bin mt7916_wa.bin mt7916_wm.bin; do
		tar -xOzf "$archive" "./lib/firmware/mediatek/$file" >"$firmware/mediatek/$file"
	done
	cp "$inputs/signed-regdb/lib/firmware/"regulatory.db{,.p7s} "$firmware/"
	cp "$board_inputs/f7615-mcode-mtk.bin" "$firmware/zte/zx279133/mcode_mtk.bin"
	if [[ ${F7615_IMAGE_KIT:-0} == 1 ]]; then
		(cd "$firmware" && grep -v 'zte/zx279133/mcode_mtk.bin$' "$src/early-firmware.sha256" | sha256sum -c -)
	else
		(cd "$firmware" && sha256sum -c "$src/early-firmware.sha256")
	fi
	files=$(awk '{print $2}' "$src/early-firmware.sha256" | paste -sd ' ' -)
	printf 'CONFIG_EXTRA_FIRMWARE="%s"\nCONFIG_EXTRA_FIRMWARE_DIR="%s"\n' "$files" "$firmware" >>requested.config
fi
KCONFIG_ALLCONFIG="$out/requested.config" "${kmake[@]}" allnoconfig
while read -r option; do
	grep -Fqx "$option" kbuild/.config || { echo "Missing setting: $option" >&2; exit 1; }
done <requested.config
"${kmake[@]}" -j"${JOBS:-12}" Image modules
cpp -nostdinc -undef -D__DTS__ -x assembler-with-cpp -P -I "$kernel/include" \
	-I "$kernel/arch/arm64/boot/dts/zte" "$board_dts" |
	dtc -i "$board_inputs" -I dts -O dtb -o f7615.dtb
gzip -nc -9 kbuild/arch/arm64/boot/Image >Image.gz
