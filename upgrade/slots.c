// SPDX-License-Identifier: GPL-2.0-only
/* F7615UV3b ab1. The OS gets no writable view of its own FIT or SquashFS.
 * Only the signed-image frontend invokes this helper. MTD names, offsets,
 * sizes, boot state and erase geometry come from the provisioned board.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#ifndef SIMULATOR
#include <sys/ioctl.h>
#include <sys/sysmacros.h>
#include <mtd/mtd-user.h>
#endif

enum { BLOCK = 0x20000, PAGE = 2048, FIT = 0x640000, ROOT = 0x500000 };
enum { ACTIVE, CURRENT_FIT, NEXT_ROOT, NEXT_FIT, TRIAL, OK_A, OK_B, NPART };
struct area {
	const char *name;
	unsigned off, size;
	int fd;
};
static struct area parts[NPART];
static unsigned char blank[BLOCK], check[BLOCK];
static char slot;
static int trial;

static void fail(const char *msg)
{
	fprintf(stderr, "F7615 ab1: %s\n", msg);
	exit(1);
}

static void layout(void)
{
	int a = slot == 'A';
	parts[ACTIVE] = (struct area){"openwrt-root", a ? 0x2140000 : 0x2700000, ROOT, -1};
	parts[CURRENT_FIT] = (struct area){"f76-current-fit", a ? 0x3f40000 : 0x2c00000, FIT, -1};
	parts[NEXT_ROOT] = (struct area){"f76-next-root", a ? 0x2700000 : 0x2140000, ROOT, -1};
	parts[NEXT_FIT] = (struct area){"f76-next-fit", a ? 0x2c00000 : 0x3f40000, FIT, -1};
	parts[TRIAL] = (struct area){"f76-trial", 0x4580000, BLOCK, -1};
	parts[OK_A] = (struct area){"f76-ok-a", 0x45c0000, BLOCK, -1};
	parts[OK_B] = (struct area){"f76-ok-b", 0x4600000, BLOCK, -1};
	memset(blank, 0xff, BLOCK);
}

#ifndef SIMULATOR
static unsigned attr(int index, const char *key)
{
	char path[128];
	unsigned value;
	snprintf(path, sizeof(path), "/sys/class/mtd/mtd%d/%s", index, key);
	FILE *f = fopen(path, "r");
	if (!f || fscanf(f, "%u", &value) != 1)
		fail("MTD attribute unavailable");
	fclose(f);
	return value;
}

static void scan(int write_mode)
{
	char line[512], name[64], dev[64];
	int index, count = 0;
	FILE *f = fopen("/proc/cmdline", "r");
	if (!f || !fgets(line, sizeof(line), f) || !strchr(line, '\n'))
		fail("cannot read boot arguments");
	fclose(f);
	int ns = 0, nt = 0, nl = 0, nr = 0;
	for (char *p = strtok(line, " \n"); p; p = strtok(NULL, " \n")) {
		if (!strncmp(p, "f76.slot=", 9)) {
			if (strcmp(p,"f76.slot=A") && strcmp(p,"f76.slot=B")) fail("slot");
			slot = p[9]; ns++;
		} else if (!strncmp(p, "f76.boot=", 9)) {
			if (strcmp(p,"f76.boot=trial") && strcmp(p,"f76.boot=stable")) fail("mode");
			trial = !strcmp(p, "f76.boot=trial"); nt++;
		} else if (!strcmp(p, "f76.layout=ab1")) nl++;
		else if (!strncmp(p, "root=", 5)) {
			if (strcmp(p, "root=/dev/mtdblock6")) fail("root");
			nr++;
		}
	}
	if (ns != 1 || nt != 1 || nl != 1 || nr != 1)
		fail("legacy or RAM boot, no provisioned A/B loader");
	layout();
	f = fopen("/proc/mtd", "r");
	if (!f) fail("no MTD");
	while (fgets(line, sizeof(line), f)) {
		unsigned size, erase;
		if (sscanf(line, "mtd%d: %x %x \"%63[^\"]\"", &index, &size, &erase, name) != 4)
			continue;
		for (int i = 0; i < NPART; i++) {
			struct area *p = &parts[i];
			if (strcmp(p->name, name)) continue;
			if (p->fd != -1 || (i == ACTIVE && index != 6) ||
			    attr(index, "offset") != p->off || size != p->size || erase != BLOCK)
				fail("unexpected partition map");
			snprintf(dev, sizeof(dev), "/dev/mtd%d", index);
			p->fd = open(dev, O_CLOEXEC | O_NOFOLLOW |
			             (write_mode && i >= NEXT_ROOT ? O_RDWR | O_SYNC : O_RDONLY));
			struct stat st;
			struct mtd_info_user m;
			if (p->fd < 0 || fstat(p->fd, &st) || !S_ISCHR(st.st_mode) ||
			    major(st.st_rdev) != 90 || minor(st.st_rdev) != (unsigned)index * 2 ||
			    ioctl(p->fd, MEMGETINFO, &m) || m.type != MTD_NANDFLASH ||
			    m.erasesize != BLOCK || m.writesize != PAGE || m.size != p->size ||
			    !!(m.flags & MTD_WRITEABLE) != (i >= NEXT_ROOT))
				fail("unexpected MTD device, geometry or permissions");
			for (long long b = 0; b < p->size; b += BLOCK)
				if (ioctl(p->fd, MEMGETBADBLOCK, &b) != 0)
					fail("bad block or unsupported bad-block query");
			count++;
		}
	}
	fclose(f);
	if (count != NPART) fail("missing partitions");
}

static void readback(int i, unsigned off, void *buf)
{
	if (pread(parts[i].fd, buf, BLOCK, off) != BLOCK) fail("short NAND read");
}

static void erase(int i, unsigned off)
{
	struct erase_info_user e = { .start = off, .length = BLOCK };
	if (i < NEXT_ROOT || off % BLOCK || off >= parts[i].size ||
	    ioctl(parts[i].fd, MEMERASE, &e)) fail("NAND erase failed");
}

static void program(int i, unsigned off, const unsigned char *buf, size_t len)
{
	if (i < NEXT_ROOT || off % BLOCK || off >= parts[i].size || len > BLOCK ||
	    pwrite(parts[i].fd, buf, len, off) != (ssize_t)len)
		fail("NAND write failed");
}
#else
#include "simulator.h"
#endif

static int marker(int i)
{
	readback(i, 0, check);
	if (!memcmp(check, blank, BLOCK)) return 0;
	if (memcmp(check + PAGE, blank, BLOCK - PAGE)) return -1;
	for (int j = 1; j < PAGE; j++)
		if (check[j] != check[0]) return -1;
	return (check[0] == 'A' || check[0] == 'B') ? check[0] : -1;
}

static void clear_marker(int i)
{
	erase(i, 0);
	if (marker(i)) fail("marker erase readback");
}

static void publish(int i, char target)
{
	unsigned char page[PAGE];
	if (marker(i)) fail("marker not empty");
	memset(page, target, PAGE);
	program(i, 0, page, PAGE);
	if (marker(i) != target) fail("marker write readback");
}

static void compare(int i, const unsigned char *src)
{
	for (unsigned off = 0; off < parts[i].size; off += BLOCK) {
		readback(i, off, check);
		if (memcmp(src + off, check, BLOCK)) fail("image readback mismatch");
	}
}

/* A previous published trial must either boot or be cancelled first.
 * At no point do we remove the current confirmed marker during a stage. */
static void stage(const unsigned char *data)
{
	int active = slot == 'A' ? OK_A : OK_B;
	int next = slot == 'A' ? OK_B : OK_A;
	char target = slot == 'A' ? 'B' : 'A';
	if (trial || marker(active) != slot || marker(TRIAL)) fail("not stable or trial pending");
	if (marker(next)) clear_marker(next);
	for (int i = NEXT_FIT; i >= NEXT_ROOT; i--)
		for (unsigned off = 0; off < parts[i].size; off += BLOCK)
			erase(i, off);
	for (int i = NEXT_ROOT; i <= NEXT_FIT; i++) {
		const unsigned char *src = data + (i == NEXT_ROOT ? FIT : 0);
		for (unsigned off = 0; off < parts[i].size; off += BLOCK)
			if (memcmp(src + off, blank, BLOCK))
				program(i, off, src + off, BLOCK);
		compare(i, src);
	}
	if (marker(active) != slot) fail("confirmed marker changed");
	publish(TRIAL, target);
}

static void confirm(void)
{
	int active = slot == 'A' ? OK_A : OK_B;
	int prev = slot == 'A' ? OK_B : OK_A;
	char before = slot == 'A' ? 'B' : 'A';
	if (!trial || marker(TRIAL) || marker(prev) != before || marker(active))
		fail("no consumed trial with intact previous slot");
	publish(active, slot);
	clear_marker(prev);
}

#ifndef SIMULATOR
int main(int argc, char **argv)
{
	if (argc < 2) fail("missing action");
	int staging = !strcmp(argv[1], "stage") && argc == 3;
	int ack = !strcmp(argv[1], "confirm") && argc == 2;
	scan(staging || ack);
	int active = slot == 'A' ? OK_A : OK_B;
	if (staging) {
		int fd = open(argv[2], O_RDONLY | O_NOFOLLOW);
		struct stat st;
		unsigned char *buf = malloc(FIT + ROOT);
		if (fd < 0 || fstat(fd, &st) || !S_ISREG(st.st_mode) || !buf ||
		    st.st_size != FIT + ROOT || pread(fd, buf, FIT + ROOT, 0) != FIT + ROOT ||
		    memcmp(buf, "\xd0\x0d\xfe\xed", 4) || memcmp(buf + FIT, "hsqs", 4))
			fail("invalid verified payload");
		stage(buf);
		free(buf);
		close(fd);
	} else if (ack) {
		confirm();
	} else if (!strcmp(argv[1], "status") && argc == 2) {
		const char *mode = trial ? "trial" : "stable";
		if (marker(active) == slot && !marker(TRIAL)) mode = trial ? "confirmed" : "stable";
		else if (!trial && marker(active) == slot && marker(TRIAL) == (slot == 'A' ? 'B' : 'A')) mode = "pending";
		else if (!trial || marker(active) || marker(TRIAL) ||
			 marker(slot == 'A' ? OK_B : OK_A) != (slot == 'A' ? 'B' : 'A')) mode = "fault";
		printf("%c %s\n", slot, mode);
	} else fail("unknown action");
	return 0;
}
#endif
