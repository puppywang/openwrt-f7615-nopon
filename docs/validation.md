# Reference hardware validation

Reference board. ZTE ZXHN F7615UV3b, ZX279133 SoC, MT7916 on two PCIe root ports, three integrated gigabit ports and RTL8221B 2.5GbE. The installed reference uses OpenWrt 25.12.6 and Linux 6.18.38-f7615+.

The original release source rebuilt the FIT, SquashFS and RAM image in isolated workspaces with GNU cross GCC 13 and OpenWrt cross GCC 14.4. With the reference compiler and board inputs, the original NAND kernel FIT matched the installed reference FIT byte for byte.

The rebuilt GCC 14.4 RAM FIT also booted on the reference F7615UV3b. The serial console reported all eleven flash partitions as read-only, no attached UBI device, both Wi-Fi PHYs and working wired connectivity to each of the two attached endpoints.

| Path | Evidence on the reference board |
| --- | --- |
| Wi-Fi STA | 5 GHz, 160 MHz association, upstream DHCP, NAT and repeated reconnect |
| Wi-Fi ⇄ LAN | Bidirectional numbered UDP delivery and increased PPE counters in both IPv4 NAT directions |
| LAN ⇄ LAN | Dual-port untagged IPv4 and IPv6 delivery in both directions, including a long TCP load |
| FDB lifecycle | Per-MAC removal and migration while forwarding between the other active hosts continued |
| Policy fallback | Hardware bridge disabled for tested VLAN filtering and port isolation cases, with Linux forwarding as appropriate |
| Flow revocation | A conntrack policy change removed the affected hardware flow while a different client's hardware flow remained in use |
| Recovery | Earlier dual-layout installation was verified by full kernel1 readback, default NAND boot and UART fallback |

## Wired TCP close handling

On the original firmware, an aborted hardware-offloaded IPv4 connection could remain established in conntrack for about two hours. Jumping to the native parser at PC 538 still allowed a second flow lookup. The revised wired ingress sends SYN, FIN and RST through the native CPU exception path before that lookup. Ordinary TCP data and UDP retain their existing hardware path. The image sets a default conntrack limit of 16384, overridable in `/etc/sysctl.conf`.

The revised 60-instruction program was installed in PPU RAM on the running reference kernel. Both wired test clients produced observable TCP resets on Linux ingress and wireless egress. After a service stop and start, all 12 test connections entered hardware offload and disappeared from conntrack within about a minute of close or abort. The integrated kernel booted twice with the experimental B device tree and an isolated RAM root. The installed reference kernel reloaded its separate fix automatically on both returns to NAND. A post-reboot pair of hardware-offloaded FIN and RST connections had both disappeared at 56.5 seconds.

Run `python3 -B scripts/test_tcp_control.py` to exercise the encoded branch targets, all 256 TCP flag bytes, the CPU exception prologue and protocol fallback. This test also runs before the image build.

## Signed A/B updates

The OEM monitor compared the entire 48 MiB kernel1 region with its reference image. Three marker blocks read back blank. With markers emulated in DRAM, the monitor selected B once, rejected the consumed trial and launched the read-only B image from TFTP via the trial command chain. All 17 MTD partitions were read-only. The RAM tests did not modify the boot environment.

On the same board, with approval to reclaim the B region, the monitor compared the whole slot before and after adding B. It consumed a real trial marker and booted B from NAND. With no confirmation, the trial service restarted the router after five minutes. The serial harness reinstated the same temporary boot variables at that reset, and the monitor automatically selected the original f25 image. Its kernel and the old TCP service were checked after reconnect. A fresh full-slot comparison then verified the single B confirmation page and unchanged original system. After a stable B test the monitor saved the boot plan once and reset. The board selected B unattended and associated with the AP about 24 seconds after kernel handoff.

Linux readback matched both roots, both FITs and all three marker blocks. The signed-package preflight passed and rejected a modified copy. Two hardware-offloaded TCP connections closed by FIN and RST were both absent at 56.4 seconds on the integrated kernel. Neither a subsequent Linux write into A nor a hardware power interruption was tested. The first B commissioning uses a console-written confirmation marker because the earlier A system has no ab1 confirmation record.

## Scope

These observations apply to the reference system and tested topology. The release provides the sources to reproduce the port with another board's own calibration. PON registration, FTTR, general hardware VLAN switching and other F7615 revisions were outside these tests. Internet speed depends on the upstream AP, radio conditions and the test endpoint.
