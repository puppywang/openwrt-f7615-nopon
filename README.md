# OpenWrt for ZTE F7615UV3b without PON

`openwrt-f7615-nopon` adapts OpenWrt 25.12.6 and Linux 6.18.38 to the ZTE ZXHN F7615UV3b with a ZX279133 SoC and MediaTek MT7916 Wi-Fi. The intended use is an OpenWrt Ethernet gateway with a 5 GHz Wi-Fi station uplink. [Download the precompiled image kit](https://github.com/puppywang/openwrt-f7615-nopon/releases/latest) and [assemble images locally](docs/download.md).

- Four Ethernet netdevs with one 2.5GbE PHY and three gigabit PHYs.
- Open-source `mt76` and 5 GHz APClient operation under netifd and LuCI.
- Bidirectional WOE DMA and PPE flow offload for eligible IPv4 NAT flows between Wi-Fi and Ethernet.
- Hardware switching for eligible untagged known-unicast traffic on a regular LAN bridge, with Linux FDB notifications and software fallback for unsupported topology or policy.
- A LuCI hardware acceleration page with English and Simplified Chinese translations.

The reference NAND build was tested with a 5 GHz/160 MHz STA connected to an external AP. Hardware counters increased in both IPv4 NAT directions. LAN-to-LAN tests covered IPv4 and IPv6 frames, a stale or moved MAC, and software fallback with VLAN filtering and bridge isolation. See the [validation notes](docs/validation.md) for the tested scope.

PON and FTTR optical operation are outside the scope of this port. The supported hardware is **F7615UV3b with ZX279133 and MT7916**. Confirm your NAND layout before considering a persistent installation. Start with the read-only RAM image.

## Build and test

1. [Prepare the board-specific input files and build the images](docs/build.md).
2. [Boot from RAM over UART and TFTP](docs/boot.md).
3. Configure the station uplink and hardware flow offload as described in the boot guide.

Both the downloaded kit and the source build use the owner's MT7916 calibration and matching OEM NPU microcode. See [source and licensing notes](NOTICE.md).

## 中文

这是中兴 F7615UV3b 的无 PON OpenWrt 移植。支持四个有线口、5 GHz 无线上联、Wi-Fi 与有线间的双向 IPv4 NAT 硬件转发，以及符合条件的普通 LAN 网桥硬件交换。

从 [Releases](https://github.com/puppywang/openwrt-f7615-nopon/releases/latest) 下载预编译套件，按[下载说明](docs/download.md)填入自己的设备数据后生成镜像，无需重新编译。首次使用按[启动文档](docs/boot.md)做只读 RAM 验收。

## Credits

The kernel base is [cnjn's ZX279133 Linux tree](https://github.com/cnjn/linux-mainline-zte-zxslc-sr1010/tree/e1efdeed1398eeb9e6b950a757ae9d6f7293736d). The userspace is built with the [OpenWrt 25.12.6 ImageBuilder](https://downloads.openwrt.org/releases/25.12.6/targets/armsr/armv8/). See the [ZX279133 NPU programming handbook](https://github.com/cnjn/zx279133_npu) for packet-engine background.
