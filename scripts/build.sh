#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
default_root=$repo/build
export F7615_IMAGE_KIT=0
case "${1:-}" in
	--image-kit) F7615_IMAGE_KIT=1; default_root=$repo/build-image-kit; shift ;;
esac
if [[ $# -ne 0 ]]; then
	printf 'Usage: bash scripts/build.sh [--image-kit]\n' >&2
	exit 2
fi
export F7615_BUILD_ROOT=${F7615_BUILD_ROOT:-$default_root}
mkdir -p "$F7615_BUILD_ROOT"
F7615_BUILD_ROOT=$(cd "$F7615_BUILD_ROOT" && pwd)

export F7615_PCIE=1 F7615_MDIO=1 F7615_LAN_PHY=1 F7615_LAN=1
export F7615_GIGE_PORTS=1 F7615_WIFI_OFFLOAD=1 F7615_WOE_TXFREE=1
export F7615_NAND=1 F7615_WOE_INTEGRATED=1
export F7615_PO2LMO=${F7615_PO2LMO:-$F7615_BUILD_ROOT/luci/modules/luci-base/src/po2lmo}

if [[ $F7615_IMAGE_KIT == 1 ]]; then
	export F7615_BOARD_INPUTS=$F7615_BUILD_ROOT/image-kit-input
	python3 "$repo/scripts/image_inputs.py" "$F7615_BOARD_INPUTS"
else
	export F7615_BOARD_INPUTS=$F7615_BUILD_ROOT/runtime-input
fi

python3 -B "$repo/scripts/test_tcp_control.py"
bash "$repo/scripts/prepare.sh"
bash "$repo/owrt/mainline/runtime/build-kernel.sh"
bash "$repo/owrt/mainline/runtime/compose-nand.sh"
if [[ $F7615_IMAGE_KIT == 1 ]]; then
	bash "$repo/scripts/package-image-kit.sh"
else
	bash "$repo/owrt/mainline/runtime/compose-ram.sh"
fi
