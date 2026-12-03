#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
base=${F7615_BUILD_ROOT:-$repo/build}
inputs=$base/runtime-input
mkdir -p "$inputs"
input_eeprom=$inputs/f7615-mt7916-eeprom.bin
input_mcode=$inputs/f7615-mcode-mtk.bin
if [[ ${F7615_IMAGE_KIT:-0} != 1 ]]; then
	if [[ ! -s $input_eeprom || ! -s $input_mcode ]]; then
		printf 'Provide the local EEPROM and OEM microcode described in docs/build.md under %s\n' "$inputs" >&2
		exit 1
	fi
	python3 "$repo/scripts/extract-eeprom.py" "$input_eeprom"
	printf '%s  %s\n' af2b2dc17ceb4e1abfbaf15a575d8bb37c15dc79598969cf9b9fd99b143ce3cf \
		"$input_mcode" | sha256sum --check --status
fi

checkout() {
	local directory=$1 remote=$2 commit=$3
	if [[ ! -e $directory ]]; then
		git init --quiet "$directory"
		git -C "$directory" remote add origin "$remote"
	fi
	if ! git -C "$directory" rev-parse --verify --quiet HEAD >/dev/null; then
		git -C "$directory" fetch --depth=1 origin "$commit"
		git -C "$directory" checkout --quiet --detach FETCH_HEAD
	fi
	[[ $(git -C "$directory" rev-parse HEAD) == "$commit" ]]
}

fetch() {
	local url=$1 file=$2 checksum=$3
	if [[ ! -f $file ]]; then
		curl -fLSs --max-time 240 --retry 2 -o "$file.part" "$url"
		printf '%s  %s\n' "$checksum" "$file.part" | sha256sum -c -
		mv -- "$file.part" "$file"
	fi
	printf '%s  %s\n' "$checksum" "$file" | sha256sum -c -
}

checkout "$base/linux-mainline-zte-zxslc-sr1010" \
	https://github.com/cnjn/linux-mainline-zte-zxslc-sr1010.git e1efdeed1398eeb9e6b950a757ae9d6f7293736d

po2lmo=${F7615_PO2LMO:-$base/luci/modules/luci-base/src/po2lmo}
if [[ ! -x $po2lmo ]]; then
	if [[ $po2lmo != "$base/luci/modules/luci-base/src/po2lmo" ]]; then
		printf 'Cannot execute %s\n' "$po2lmo" >&2
		exit 1
	fi
	checkout "$base/luci" https://github.com/immortalwrt/luci.git 5fc1fac5684cac6eee2c7fbff78c65b867980dd8
	make -C "$base/luci/modules/luci-base/src" po2lmo
fi

regpkg=wireless-regdb_2026.05.30-0ubuntu1~24.04.1_all.deb
fetch "https://archive.ubuntu.com/ubuntu/pool/main/w/wireless-regdb/$regpkg" "$inputs/$regpkg" \
	e4ee541d99f009f1225100fead946907afe3ad9b614fd5707f7363d7a9c03d39
dpkg-deb -x "$inputs/$regpkg" "$inputs/signed-regdb"

ib=openwrt-imagebuilder-25.12.6-armsr-armv8.Linux-x86_64
fetch "https://downloads.openwrt.org/releases/25.12.6/targets/armsr/armv8/$ib.tar.zst" \
	"$inputs/$ib.tar.zst" 3d0128148395314c510fe7adfc5996cecec51f3011ea2acc560a9c21772301cf
[[ -f $inputs/$ib/Makefile ]] || tar --zstd -xf "$inputs/$ib.tar.zst" -C "$inputs"

target=$inputs/$ib/bin/targets/armsr/armv8
packages='luci-light wpad-basic-mbedtls wpa-cli hostapd-utils iw-full wifi-scripts wireless-regdb kmod-mt7916-firmware iperf3 ethtool ip-full'
archive=$target/openwrt-25.12.6-armsr-armv8-generic-rootfs.tar.gz
manifest=$target/openwrt-25.12.6-armsr-armv8-generic.manifest
if [[ ! -s $archive || ! -s $manifest ]]; then
	make -C "$inputs/$ib" image PROFILE=generic PACKAGES="$packages"
fi
for pkg in $packages; do
	grep -q "^$pkg " "$manifest" || { printf 'Missing ImageBuilder package %s\n' "$pkg" >&2; exit 1; }
done
