#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Separate opt-in target for a provisioned ab1 machine. Never flashes the board.
set -euo pipefail
[[ $# == 3 ]] || { echo "build.sh component-directory key-prefix new-output-directory" >&2; exit 2; }
src=$(cd "$(dirname "$0")" && pwd)
in=$(realpath "$1")
key=$(realpath -m "$2")
dest=$(realpath -m "$3")
: "${CROSS_COMPILE:?set the OpenWrt aarch64 musl compiler prefix}"
: "${F7615_PO2LMO:?set the LuCI po2lmo executable}"
export LC_ALL=C SOURCE_DATE_EPOCH=1792990661
umask 022
test -s "$key.pub" && test -s "$key.sec"
test ! -e "$dest"
mkdir -p "$(dirname "$dest")"
tmp=$(mktemp -d "$(dirname "$dest")/.f76-ab1.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
mkdir -m 0700 out
"${CROSS_COMPILE}gcc" -Os -s -std=c11 -Wall -Wextra -Werror -Wl,-z,relro,-z,now "$src/slots.c" -o slots
cp -R "$src/files" pkg
mkdir -p pkg/usr/{libexec,lib/lua/luci/i18n} pkg/etc/rc.d
install -m 0644 "$key.pub" pkg/etc/f7615-upgrade.pub
install -m 0755 slots pkg/usr/libexec/f7615-slots
chmod 0755 pkg/usr/sbin/f7615-upgrade pkg/sbin/sysupgrade pkg/etc/init.d/f7615-trial
ln -s ../init.d/f7615-trial pkg/etc/rc.d/S14f7615-trial
"$F7615_PO2LMO" pkg/zh.po pkg/usr/lib/lua/luci/i18n/f7615-upgrade.zh-cn.lmo
rm pkg/zh.po
# Package files copied by .tar.gz may have restrictive mtime or directory permissions.
find pkg -type d -exec chmod 755 {} +
find pkg -type f ! -perm /111 -exec chmod 644 {} +
export in
fakeroot bash -eu <<'ROOT'
unsquashfs -no-progress -d tree "$in/f7615-root.squashfs" >/dev/null
test -f tree/lib/preinit/79_f7615_nand_overlay
for f in usr/bin/fwtool usr/bin/usign usr/bin/jsonfilter; do test -x "tree/$f"; done
cp -a pkg/. tree/
chown -hR 0:0 tree
mksquashfs tree out/ab1-root.squashfs -noappend -comp xz -b 256K -processors 4 -no-progress >/dev/null
ROOT
test "$(stat -c %s out/ab1-root.squashfs)" -le $((0x500000))
unsquashfs -cat out/ab1-root.squashfs usr/libexec/f7615-slots | cmp - slots
unsquashfs -cat out/ab1-root.squashfs etc/f7615-upgrade.pub | cmp - "$key.pub"
python3 -B "$src/package.py" "$in" "$key"
# On the legacy system install only the validator, translations and view.
mkdir out/preview
cp -R pkg/usr pkg/www out/preview/
mkdir -p out/preview/etc
cp pkg/etc/f7615-upgrade.pub out/preview/etc/
rm out/preview/usr/libexec/f7615-slots
rmdir out/preview/usr/libexec
test ! -e out/preview/sbin/sysupgrade
gcc -O2 -std=c11 -Wall -Wextra -Werror -DSIMULATOR "$src/slots.c" -o test-slots
if ! ./test-slots out/f7615-ab1.bin 2>expected-failures.log; then
	cat expected-failures.log >&2
	exit 1
fi
python3 -B "$src/test_boot.py" out
node "$src/test_view.js"
(cd out && sha256sum ab1-root.squashfs ab1-kernel.itb f7615-ab1.bin > SHA256SUMS && sha256sum -c SHA256SUMS)
mv out "$dest"
