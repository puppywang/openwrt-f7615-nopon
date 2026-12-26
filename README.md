# OpenWrt for ZTE F7615UV3b without PON

`openwrt-f7615-nopon` adapts OpenWrt 25.12.6 and Linux 6.18.38 to the ZTE ZXHN F7615UV3b with a ZX279133 SoC and MediaTek MT7916 Wi-Fi. The intended use is an OpenWrt Ethernet gateway with a 5 GHz Wi-Fi station uplink. [Download the precompiled image kit](https://github.com/puppywang/openwrt-f7615-nopon/releases/latest) and [assemble images locally](docs/download.md).

- Four Ethernet netdevs with one 2.5GbE PHY and three gigabit PHYs.
- Open-source `mt76` and 5 GHz APClient operation under netifd and LuCI.
- Bidirectional WOE DMA and PPE flow offload for eligible IPv4 NAT flows between Wi-Fi and Ethernet.
- Hardware switching for eligible untagged known-unicast traffic on a regular LAN bridge, with Linux FDB notifications and software fallback for unsupported topology or policy.
- A LuCI hardware acceleration page with English and Simplified Chinese translations.
- Wired TCP SYN, FIN and RST packets reach Linux connection tracking while eligible data packets stay in hardware. The default connection limit is 16,384.

The reference NAND build was tested with a 5 GHz/160 MHz STA connected to an external AP. Hardware counters increased in both IPv4 NAT directions. LAN-to-LAN tests covered IPv4 and IPv6 frames, a stale or moved MAC, and software fallback with VLAN filtering and bridge isolation. See the [validation notes](docs/validation.md) for the tested scope.

PON and FTTR optical operation are outside the scope of this port. The supported hardware is **F7615UV3b with ZX279133 and MT7916**. Confirm your NAND layout before considering a persistent installation. Start with the read-only RAM image.

## Build and test

1. [Prepare the board-specific input files and build the images](docs/build.md).
2. [Boot from RAM over UART and TFTP](docs/boot.md).
3. Configure the station uplink and hardware flow offload as described in the boot guide.

Both the downloaded kit and the source build use the owner's MT7916 calibration and matching OEM NPU microcode. See [source and licensing notes](NOTICE.md).

## Experimental signed updates

The [ab1 upgrade target](upgrade/README.md) is a separate, opt-in build for a board provisioned and tested over UART. It adds a LuCI firmware page and a one-time trial with a five-minute confirmation window. The two systems share the existing configuration. The public image kit does not provision slots or contain a signed update. See [the hardware tests and remaining limits](docs/validation.md#signed-ab-updates).

## 中文

这是中兴 F7615UV3b 的无 PON OpenWrt 移植。支持四个有线口、5 GHz 无线上联、Wi-Fi 与有线间的双向 IPv4 NAT 硬件转发，以及符合条件的普通 LAN 网桥硬件交换。

从 [Releases](https://github.com/puppywang/openwrt-f7615-nopon/releases/latest) 下载预编译套件，按[下载说明](docs/download.md)填入自己的设备数据后生成镜像，无需重新编译。首次使用按[启动文档](docs/boot.md)做只读 RAM 验收。

源码已修复有线 TCP 连接关闭后长期占用连接表的问题，默认连接上限为 16384。普通数据仍可走硬件转发。

[实验性 A/B 签名升级](upgrade/README.md)需先通过串口完成设备专属的布局迁移和回退验证。迁移后可通过 LuCI 试运行新系统，五分钟内未确认时由启动服务请求重启。两套系统共享配置。公开 Image Kit 不包含本机签名包，不能直接用于在线升级。

## Credits

The kernel base is [cnjn's ZX279133 Linux tree](https://github.com/cnjn/linux-mainline-zte-zxslc-sr1010/tree/e1efdeed1398eeb9e6b950a757ae9d6f7293736d). The userspace is built with the [OpenWrt 25.12.6 ImageBuilder](https://downloads.openwrt.org/releases/25.12.6/targets/armsr/armv8/). See the [ZX279133 NPU programming handbook](https://github.com/cnjn/zx279133_npu) for packet-engine background.
