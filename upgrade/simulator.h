/* SPDX-License-Identifier: GPL-2.0-only
 * Compiled instead of the MTD layer in the host test. Never opens a device.
 */
#include <assert.h>
#include <sys/wait.h>
static void stage(const unsigned char *);
static void confirm(void);
static int marker(int);
static unsigned char flash[0x3000000], payload[FIT + ROOT];
static int writes, inject;
static char original;

static unsigned char *address(int i, unsigned off)
{
	assert(off % BLOCK == 0 && off < parts[i].size);
	assert(parts[i].off >= 0x1700000 && parts[i].off + parts[i].size <= 0x4700000);
	return flash + parts[i].off - 0x1700000 + off;
}

static void readback(int i, unsigned off, void *buf)
{
	memcpy(buf, address(i, off), BLOCK);
	if (inject && i == NEXT_ROOT) ((unsigned char *)buf)[0] ^= 1;
}

/* If power disappears after any erase/program, the previous marker must
 * still be available unless the new, tested system is already confirmed. */
static void boundary(void)
{
	int a = marker(OK_A) == 'A', b = marker(OK_B) == 'B';
	assert(a || b);
	if (!trial) assert(original == 'A' ? a : b);
	if (marker(TRIAL) == 'A' || marker(TRIAL) == 'B') {
		assert(marker(TRIAL) != original);
		assert(!memcmp(address(NEXT_FIT, 0), payload, FIT));
		assert(!memcmp(address(NEXT_ROOT, 0), payload + FIT, ROOT));
	}
	writes++;
}

static void erase(int i, unsigned off)
{
	assert(i >= NEXT_ROOT);
	memset(address(i, off), 0xff, BLOCK);
	boundary();
}

static void program(int i, unsigned off, const unsigned char *buf, size_t len)
{
	assert(i >= NEXT_ROOT && (len == BLOCK || len == PAGE));
	assert(!memcmp(address(i, off), blank, BLOCK));
	memcpy(address(i, off), buf, len);
	boundary();
}

static void reject(int kind)
{
	pid_t p = fork();
	assert(p >= 0);
	if (!p) {
		switch (kind) {
		case 0: inject = 1; stage(payload); break;
		case 1: trial = 1; stage(payload); break;
		case 2: memset(address(TRIAL, 0), 2, PAGE); stage(payload); break;
		case 3: confirm(); break;
		case 4: memset(address(slot == 'A' ? OK_A : OK_B, 0), 0xff, BLOCK); stage(payload); break;
		}
		_exit(0);
	}
	int status;
	assert(waitpid(p, &status, 0) == p && WIFEXITED(status) && WEXITSTATUS(status) == 1);
}

int main(int argc, char **argv)
{
	setbuf(stdout, NULL);
	assert(argc == 2);
	FILE *f = fopen(argv[1], "rb");
	assert(f && fread(payload, 1, sizeof(payload), f) == sizeof(payload));
	fclose(f);
	assert(!memcmp(payload, "\xd0\x0d\xfe\xed", 4) && !memcmp(payload+FIT, "hsqs", 4));
	for (int a = 0; a < 2; a++) {
		slot = original = a ? 'A' : 'B';
		trial = writes = 0;
		layout();
		memset(flash, 0x53, sizeof(flash));
		for (int i = TRIAL; i <= OK_B; i++) memset(address(i, 0), 0xff, BLOCK);
		memset(address(a ? OK_A : OK_B, 0), slot, PAGE);
		for (int k = 0; k < 5; k++) reject(k);
		stage(payload);
		assert(marker(TRIAL) == (a ? 'B' : 'A'));
		for (int i = ACTIVE; i <= CURRENT_FIT; i++)
			for (unsigned j = 0; j < parts[i].size; j++) assert(address(i, 0)[j] == 0x53);
		/* The monitor consumes the marker before handoff. */
		erase(TRIAL, 0);
		assert(marker(TRIAL) == 0 && marker(a ? OK_A : OK_B) == original);
		slot = a ? 'B' : 'A';
		trial = 1; layout();
		confirm();
		assert(marker(a ? OK_B : OK_A) == slot && marker(a ? OK_A : OK_B) == 0);
		printf("PASS %c to %c, %d mutation boundaries, 5 expected rejections\n", original, slot, writes);
	}
	return 0;
}
