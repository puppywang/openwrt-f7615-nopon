# Download and assemble F7615UV3b images

Get `f7615uv3b-image-kit.tar.zst` and `f7615uv3b-image-kit.tar.zst.sha256` from the [latest GitHub release](https://github.com/puppywang/openwrt-f7615-nopon/releases/latest). The [build workflow](https://github.com/puppywang/openwrt-f7615-nopon/actions/workflows/images.yml) also provides kits for individual builds.

The kit contains a precompiled Linux image, device tree, OpenWrt filesystem and a local assembly script. The MT7916 calibration and OEM microcode come from your own device. Assembly uses those files on your computer and takes no kernel or OpenWrt recompilation. The template files in the archive are intermediate build components.

On Linux, including WSL, install the local assembly tools.

```sh
sudo apt-get install python3 gzip zstd fakeroot squashfs-tools device-tree-compiler \
  u-boot-tools cpio
```

Verify both downloads and extract the kit.

```sh
sha256sum -c f7615uv3b-image-kit.tar.zst.sha256
tar --zstd -xf f7615uv3b-image-kit.tar.zst
cd f7615uv3b-image-kit
```

Obtain read-only copies of your board's `/wlan/caldata` and `/etc/mcode_133/mcode_mtk.bin` from its original firmware. For a raw NAND backup, extract the files from their filesystems. The `--eeprom` option accepts either the complete F7615 caldata file or an EEPROM previously extracted from that file. The script validates the format and the supported OEM microcode checksum.

```sh
python3 personalize.py --eeprom /path/to/your/caldata \
  --microcode /path/to/your/mcode_mtk.bin --output output
(cd output && sha256sum -c SHA256SUMS)
```

The output contains `f7615-ram.itb`, `f7615-kernel.itb` and `f7615-root.squashfs`. Start with the [read-only RAM test](https://github.com/puppywang/openwrt-f7615-nopon/blob/main/docs/boot.md). Keep your calibration, NPU microcode and personalized images local to your device.

## 中文

从 [Releases](https://github.com/puppywang/openwrt-f7615-nopon/releases/latest) 下载镜像套件与校验文件。按上面的命令解包后，把自己设备导出的 `caldata` 和匹配的 `mcode_mtk.bin` 交给 `personalize.py`。脚本直接组装已编译的组件，生成可供本机使用的 RAM、NAND 内核与根文件系统镜像。首次使用请通过串口启动只读 RAM 镜像。
