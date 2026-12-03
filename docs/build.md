# Build from source

Use an x86-64 Linux host with Git, a host C compiler, an AArch64 cross compiler, Python 3 and the tools used by OpenWrt ImageBuilder. The following command installs them on Debian or Ubuntu.

```sh
sudo apt-get install build-essential gcc-aarch64-linux-gnu binutils-aarch64-linux-gnu \
  flex bison bc libssl-dev libelf-dev libncurses-dev gettext git curl file rsync unzip \
  python3 fakeroot squashfs-tools device-tree-compiler u-boot-tools cpio zstd
```

`scripts/build.sh` defaults to `aarch64-linux-gnu-`. Set `CROSS_COMPILE` to a different compiler prefix if desired. The reference build used GCC 14.4.0 from an OpenWrt toolchain. `JOBS` controls kernel build parallelism. `F7615_BUILD_ROOT` may point to a dedicated directory outside the source checkout. The build downloads pinned source and checks the SHA-256 of the ImageBuilder and signed regulatory database packages.

## Local input files

On the device's own OEM firmware, obtain a copy of the original `/wlan/caldata` file and `/etc/mcode_133/mcode_mtk.bin` from its root filesystem. Use read-only copies from the running system or its backups. The `wlan` partition in the reference device is JFFS2. For a partition backup, mount or extract it read-only and select the `caldata` file from the filesystem. Taking the first 4096 bytes of the raw NAND partition would include filesystem metadata.

Run these commands from the root of the repository to prepare the default input paths.

```sh
mkdir -p build/runtime-input
chmod 700 build/runtime-input
python3 scripts/extract-eeprom.py /path/to/your/caldata \
  --output build/runtime-input/f7615-mt7916-eeprom.bin
install -m 0600 /path/to/your/mcode_mtk.bin build/runtime-input/f7615-mcode-mtk.bin
```

The extractor accepts the 196608-byte F7615 caldata layout or an existing 4096-byte EEPROM for MT7916 with no extra precal data. Its checks cover the chip ID and format. Always use the EEPROM from the board where the image will run.

The PPE and WOE patches depend on the OEM microcode revision with SHA-256 `af2b2dc17ceb4e1abfbaf15a575d8bb37c15dc79598969cf9b9fd99b143ce3cf`. If your OEM file has another hash, retain your existing firmware until its microcode layout has been checked against the port.

## Produce the images

```sh
bash scripts/build.sh
```

The build puts the following files in `build/f7615-woe-nand/`.

| File | Purpose |
| --- | --- |
| `f7615-ram.itb` | UART/TFTP trial with an initramfs and read-only NAND partitions |
| `f7615-kernel.itb` | Kernel and device tree for the separately documented dual-layout NAND installation |
| `f7615-root.squashfs` | Matching OpenWrt root filesystem |
| `SHA256SUMS` | Checksums of the three local artifacts |

The image uses a custom 6.18.38 kernel. Use modules built from this kernel and config. The build includes its matching conntrack netlink module.
