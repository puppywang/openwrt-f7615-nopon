#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
export F7615_BUILD_ROOT=${F7615_BUILD_ROOT:-$repo/build}
mkdir -p "$F7615_BUILD_ROOT"
F7615_BUILD_ROOT=$(cd "$F7615_BUILD_ROOT" && pwd)

export F7615_PCIE=1 F7615_MDIO=1 F7615_LAN_PHY=1 F7615_LAN=1
export F7615_GIGE_PORTS=1 F7615_WIFI_OFFLOAD=1 F7615_WOE_TXFREE=1
export F7615_NAND=1 F7615_WOE_INTEGRATED=1
export F7615_PO2LMO=${F7615_PO2LMO:-$F7615_BUILD_ROOT/luci/modules/luci-base/src/po2lmo}

if [[ $# -ne 0 ]]; then
	printf 'Usage: bash scripts/build.sh\n' >&2
	exit 2
fi

bash "$repo/scripts/prepare.sh"
bash "$repo/owrt/mainline/runtime/build-kernel.sh"
bash "$repo/owrt/mainline/runtime/compose-nand.sh"
bash "$repo/owrt/mainline/runtime/compose-ram.sh"
