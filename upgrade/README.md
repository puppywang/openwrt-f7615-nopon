# F7615UV3b signed A/B upgrade prototype

This is an opt-in build target for an experimental layout called **ab1**. The stock flash map, existing installed F7615 images and public image kit do not provision that layout. Do not use a raw MTD write, the generic armsr upgrader or an OEM updater to install these components. The first migration requires console access and board-specific recovery testing. The package is private to a single device.

## Build and test

Run the public tests from the repository root on Linux with GCC, Linux MTD headers, Python 3 and Node.js. They use synthetic data and never open a flash device. The CI job runs them before building the regular image kit.

```sh
python3 -B upgrade/test_host.py
node upgrade/test_view.js
```

The host test checks the MTD backend at compile time, exercises the in-memory writer in both directions and replays the generated U-Boot plan. The view test uses mock LuCI calls. Testing real signatures and board compatibility requires a personalized build.

Use the OpenWrt arm64 **musl** cross compiler matching the board, host GCC, Node.js, Python 3, fakeroot, squashfs-tools, dtc, U-Boot tools, fwtool, usign and LuCI po2lmo. Start with a trusted, complete personalized build containing `Image.gz`, `f7615.dtb` and `f7615-root.squashfs`. The ABI gate currently targets 6.18.38-f7615+ and OpenWrt 25.12. The package script expects the standard 11-entry dual-layout DT. Keep the signing secret outside the build and source directories. Use an existing keypair or create a new one only when first establishing trust.

```sh
# One time, on the trusted build host, with unused paths
umask 077
mkdir -p "$HOME/.config/f7615-ab1"
key="$HOME/.config/f7615-ab1/signing"
test ! -e "$key.sec" && test ! -e "$key.pub" && usign -G -s "$key.sec" -p "$key.pub"
# Set CROSS_COMPILE, F7615_PO2LMO and the path to the host utilities first.
F7615_BUILD_ROOT=${F7615_BUILD_ROOT:-"$PWD/build"}
bash upgrade/build.sh "$F7615_BUILD_ROOT/f7615-woe-nand" "$key" "$F7615_BUILD_ROOT/ab1-out"
```

The output path must be new. The build compiles the actual writer for ARM64 and a host test from the same source. It also tests the generated monitor command sequence and the LuCI view with mock RPC. Only the public key goes into the image. The signed `f7615-ab1.bin` contains a fixed-size padded two-configuration FIT, a padded SquashFS, fwtool device metadata and an outer usign signature. The root-owned frontend checks the signature on a private snapshot, the profile, the hash of the running device's DT EEPROM and the payload digest. It passes just the verified payload to the constrained helper. No tar extraction or executable script from the uploaded image is needed. The signing key is trusted to approve the actual input code. There is no anti-downgrade counter.

## Supported actions

On the old installation use only the `preview/` files for local verification. They omit the MTD helper, init service, platform hook and sysupgrade replacement. The screen reports `legacy check-only`. A successful image check is independent of readiness to install.

```sh
f7615-upgrade status
f7615-upgrade check /tmp/update.bin
```

After console provisioning and qualification, an ab1 boot can run `sysupgrade -T /tmp/update.bin` for a read-only readiness check, followed by `sysupgrade /tmp/update.bin` for a one-boot trial. The LuCI F7615 Firmware view calls the same frontend. The compatibility wrapper supports the indicated local paths and options only. Force, reset, URL upgrades and ordinary generic backup or restore operations are unsupported. Keep the current UBIFS configuration, including existing packaged modules, compatible across both slots. Configuration changes are shared and are not rolled back by switching slots.

On a trial boot, check wired administration, DNS, the wireless uplink, NAT, forwarding and policy enforcement. Explicitly confirm with `f7615-upgrade confirm` or the view within five minutes of the trial service starting. The frontend checks both LAN and WWAN, WOE RX and a persistent overlay. After confirmation reboot normally before the next upgrade. If userspace starts and confirmation never arrives the service requests a reboot. A hang before userspace may require a power cycle. A trial is consumed before kernel launch, so the next reset should choose the previous confirmed slot. On the reference board, a one-shot B boot timed out and the original f25 system returned using a serial reload of the same volatile boot plan. A later confirmed B boot ran unattended with the plan saved. The Linux writer and two-way confirmation transitions still have simulator coverage only. See [the hardware validation notes](../docs/validation.md).

## Placement and safety case

All offsets below are **relative to the 48 MiB OEM kernel1 slot**. Both alternate device trees keep the running root at mtd6. Only the inactive root, inactive FIT and three marker blocks gain write access in addition to the existing plugin_data partition.

| Region | Offset | Size |
| --- | --- | --- |
| A root | 0x0a40000 | 0x500000 |
| A FIT | 0x2840000 | 0x640000 |
| B root | 0x1000000 | 0x500000 |
| B FIT | 0x1500000 | 0x640000 |
| One-shot trial | 0x2e80000 | 0x20000 |
| Confirmed A | 0x2ec0000 | 0x20000 |
| Confirmed B | 0x2f00000 | 0x20000 |

The B range overlaps residual OEM bytes on the reference device. Establish ownership, take a fresh full backup, inspect bad blocks and obtain approval for reuse. Do not infer free space from the absence of Linux partitions. No routine upgrade should edit the OEM environment, kernel2 or board identity and calibration data.

The helper checks the running slot, boot mode, exact MTD offsets, sizes, flags, device numbers, page and erase geometry, and bad-block status. It refuses a pending or unconfirmed trial. The inactive marker is cleared before replacing data. Both complete padded regions must read back exactly before the trial marker is published. A confirmed marker is programmed and read back before the previous marker is erased. During this interval either verified system may win a reset. A torn or unreadable marker can require manual recovery and is never a reason to force another write.

`boot-plan.json` is intended for manual review only. The plan uses the [U-Boot command parser](https://docs.u-boot.org/en/latest/usage/cmdline.html) with separate run variables, checks a complete marker block, consumes a trial by erasing the trial block and reads it back before handoff. The selected FIT configuration supplies the appropriate DT. The original f25 CRC-checked path and earlier f25_previous path remain fallbacks. The old f25 FIT will no longer match its old CRC once A is repurposed on a subsequent update. The earlier recovery FIT and patch must remain valid. FIT CRC checks cover media integrity. The signature check runs in Linux and provides no boot-time authentication.

## First deployment gates

1. Confirm the exact OEM U-Boot build, 48 MiB slot, bad-block map and available environment space. Archive a fresh environment and the entire slot. Verify independent UART recovery and the existing default path first.
2. Boot a non-writing RAM test under UART. Verify that the vendor parser stops the relevant run sequence on a failed check and that the exact trial-block erase can never skip into another range. Test the candidate with in-memory variables. Do not save a new boot command during these tests.
3. Only after explicit approval for reclaiming B, provision B alone. Read back the entire slot and compare against the expected baseline plus B. Test an unconfirmed B boot and reset to the original f25 system. Confirm a good B manually at the console for this first commissioning. Both regular marker slots initially lack a confirmed ab1 system, so the normal Linux confirm operation is intentionally unavailable during first commissioning.
4. Verify a stable B, its slot-specific MTD flags, package signature enforcement and the B-to-original fallback before persisting the reviewed monitor settings. Validate repeated cold boots. Verify the UART recovery path again before allowing an upgrade back into A.
5. Test real power loss, watchdog handling, bad-block behavior, LuCI RPC limits and restore from backups on a recoverable bench device before distribution. Remove any preview overlay copies that would shadow a future firmware update, preserving the public key and the currently working access path.

A protected installed system does not get a live write interface from this project. There is no automated first-flash command.
