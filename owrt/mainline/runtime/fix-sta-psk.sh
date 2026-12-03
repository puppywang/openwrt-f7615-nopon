#!/bin/sh
# OpenWrt 25.12.6's ucode generator quotes a 64-digit WPA2 PSK as a passphrase.
set -eu
file=${1:-/usr/share/ucode/wifi/supplicant.uc}
old='config.psk = `"${config.key}"`;'
new='config.psk = match(config.key, /^[0-9a-fA-F]{64}$/) ? config.key : `"${config.key}"`;'
grep -Fq "$new" "$file" && exit 0
[ "$(grep -Fc "$old" "$file")" = 1 ]
sed -i 's|config\.psk = `"${config\.key}"`;|config.psk = match(config.key, /^[0-9a-fA-F]{64}$/) ? config.key : `"${config.key}"`;|' "$file"
grep -Fq "$new" "$file"
