# Source and licensing

The original board-support changes and build scripts in this repository are distributed under GPL-2.0-only unless a file specifies another license. See [COPYING](COPYING). Device-tree files retain their SPDX identifiers. Existing SPDX tags and copyright notices apply to their respective files.

- Linux base. [cnjn/linux-mainline-zte-zxslc-sr1010 at e1efdeed1398](https://github.com/cnjn/linux-mainline-zte-zxslc-sr1010/tree/e1efdeed1398eeb9e6b950a757ae9d6f7293736d).
- User space and MediaTek firmware package. [OpenWrt 25.12.6 ARM64 ImageBuilder and package repositories](https://downloads.openwrt.org/releases/25.12.6/targets/armsr/armv8/).
- Translation compiler. [ImmortalWrt LuCI at 5fc1fac5684c](https://github.com/immortalwrt/luci/tree/5fc1fac5684cac6eee2c7fbff78c65b867980dd8/modules/luci-base/src), built as a separate host tool.
- Signed regulatory database. Ubuntu `wireless-regdb` package `2026.05.30-0ubuntu1~24.04.1` from the [Ubuntu archive](https://archive.ubuntu.com/ubuntu/pool/main/w/wireless-regdb/).
- ZTE NPU background. [cnjn/zx279133_npu](https://github.com/cnjn/zx279133_npu).

The device owner provides two local inputs. The MT7916 EEPROM contains device-specific calibration and may contain device addresses. The OEM NPU microcode keeps its original distribution terms. Generated images embed these inputs and are intended for local testing on the owner's hardware.
