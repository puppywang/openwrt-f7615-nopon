# Boot and check the board

## RAM trial with a serial console

Use a board-appropriate UART adapter and a dedicated Ethernet link. The reference console runs at **115200 8N1**. Connect ground and the two signal lines with the correct levels for the board. Leave the adapter's power pin disconnected. Typical addresses for the isolated link are `192.168.76.21/24` for the TFTP host and `192.168.76.240/24` for U-Boot.

Copy the locally built `f7615-ram.itb` to the host's TFTP root. Interrupt U-Boot autoboot, then set temporary variables and load the FIT. Keep the standard boot environment in flash.

```text
setenv serverip 192.168.76.21
setenv ipaddr 192.168.76.240
setenv initrd_high 0x87000000
setenv bootargs 'console=ttyAMA0,115200n8 earlycon=zteuart,mmio,0x10d0d000 clk_ignore_unused rdinit=/sbin/init panic=10'
tftpboot 0x88000000 f7615-ram.itb
crc32 0x88000000 ${filesize}
bootm 0x88000000#f7615-runtime
```

Confirm the transfer length and compare the serial CRC32 with the same local file before running `bootm`. Some factory U-Boot versions have transfer size limits. A short transfer or bad CRC means leave the running boot slot in place and use a supported loader. A reboot restores the saved boot sequence after a RAM test.

The temporary `initrd_high` limit keeps the RAM disk below the FIT and outside the 50 MiB no-map hardware buffer at 0x9ce00000. Check the relocation address and Linux reservation before testing traffic. The reference OEM loader placed the initrd inside this buffer without the limit.

Run these checks on the serial console.

```sh
cat /tmp/sysinfo/board_name
uname -r
ip -br link
cat /proc/mtd
test ! -e /sys/class/ubi/ubi0
iw phy
```

Expect board name `zte,f7615uv3b` and the four Ethernet interfaces. The RAM image uses `192.168.76.1/24` on LAN and turns off LAN DHCP and startup of SSH. Set a static address on a directly connected computer for LuCI access and configure the device password locally. Physically isolate the trial from a production LAN using the same subnet.

## APClient and acceleration checks

In LuCI, join the upstream Wi-Fi network as a station on `wwan`, which uses DHCP. The build adds `wwan` to the firewall's WAN zone. Keep the LAN subnet distinct from the upstream subnet and test DNS, upstream access and reconnect on a LAN client.

Enable both software flow offloading and hardware flow offloading in the firewall defaults, then generate routed IPv4 traffic in each direction. The LuCI Hardware Acceleration status page and the kernel's debugfs counters show whether PPE flows and the WOE RX/TX path handle the traffic. For LAN-only switching, compare two wired clients on the same bridge while checking their packet counts and the hardware bridge counters. Compare against a run with offload disabled to check VLAN filtering, bridge isolation or ingress policy changes.

## Persistent installation and rollback scope

The kernel and SquashFS files are separate pieces for the verified F7615UV3b dual layout. On the reference unit the original OpenWrt root starts at `0x0a40000` and its FIT at `0x2840000`, both **relative to the 48 MiB OEM kernel1 slot**. The slot begins at absolute NAND address `0x1700000`, so the corresponding absolute addresses are `0x2140000` and `0x3f40000`. Verify the board-specific map before using any offsets. Use the RAM procedure above to validate a new unit.

Before using a board-specific NAND installer, confirm the exact hardware revision and partitions, retain the full kernel1 slot and U-Boot environment backups, and verify the previous boot path over UART. The reference device's configured environment provided `run f25_previous` as a single-boot fallback. That command requires an existing, verified `f25_previous` definition. For the RAM trial above, a normal reset uses the unchanged saved environment.
