# SPDX-License-Identifier: GPL-2.0-only
# Called from /usr/libexec/validate_firmware_image. No generic or forced writes.
REQUIRE_IMAGE_METADATA=1
platform_check_image() {
	/usr/sbin/f7615-upgrade test "$1" || return 74
}
platform_do_upgrade() { return 1; }
