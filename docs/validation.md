# Reference hardware validation

Reference board. ZTE ZXHN F7615UV3b, ZX279133 SoC, MT7916 on two PCIe root ports, three integrated gigabit ports and RTL8221B 2.5GbE. The installed reference uses OpenWrt 25.12.6 and Linux 6.18.38-f7615+.

The release source rebuilt the FIT, SquashFS and RAM image in isolated workspaces with GNU cross GCC 13 and OpenWrt cross GCC 14.4. With the reference compiler and board inputs, the NAND kernel FIT matched the installed reference FIT byte for byte.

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

These observations apply to the reference system and tested topology. The release provides the sources to reproduce the port with another board's own calibration. PON registration, FTTR, general hardware VLAN switching and other F7615 revisions were outside these tests. Internet speed depends on the upstream AP, radio conditions and the test endpoint.
