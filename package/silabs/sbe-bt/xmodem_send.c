#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <unistd.h>

#define SOH 0x01
#define EOT 0x04
#define ACK 0x06
#define NAK 0x15
#define CAN 0x18
#define SUB 0x1A

static int fd;

static uint16_t crc16_xmodem(const unsigned char *buf, int len)
{
	uint16_t crc = 0;
	for (int i = 0; i < len; i++) {
		crc ^= (uint16_t)buf[i] << 8;
		for (int b = 0; b < 8; b++)
			crc = (crc & 0x8000) ? (uint16_t)((crc << 1) ^ 0x1021) : (uint16_t)(crc << 1);
	}
	return crc;
}

static int read_byte(int timeout_ms)
{
	struct pollfd pfd = { .fd = fd, .events = POLLIN };
	int pr = poll(&pfd, 1, timeout_ms);
	if (pr <= 0) return -1;
	unsigned char c;
	ssize_t n = read(fd, &c, 1);
	if (n == 1) return c;
	return -1;
}

static int write_all(const unsigned char *buf, int len)
{
	int off = 0;
	while (off < len) {
		ssize_t w = write(fd, buf + off, len - off);
		if (w < 0) {
			if (errno == EINTR) continue;
			perror("write");
			return -1;
		}
		off += (int)w;
	}
	return 0;
}

static int tty_open(const char *dev)
{
	fd = open(dev, O_RDWR | O_NOCTTY | O_NONBLOCK);
	if (fd < 0) { perror("open"); return -1; }
	struct termios tio;
	if (tcgetattr(fd, &tio) != 0) { perror("tcgetattr"); return -1; }
	cfmakeraw(&tio);
	tio.c_cflag |= CLOCAL | CREAD | CRTSCTS;
	tio.c_iflag &= ~(IXON | IXOFF | IXANY);
	tio.c_cc[VMIN] = 0; tio.c_cc[VTIME] = 0;
	cfsetispeed(&tio, B115200); cfsetospeed(&tio, B115200);
	if (tcsetattr(fd, TCSANOW, &tio) != 0) { perror("tcsetattr"); return -1; }
	tcflush(fd, TCIOFLUSH);
	return 0;
}

static int wait_prompt(char *resp, int respsz)
{
	char acc[512];
	int len = 0;
	int total = 0;
	unsigned char nl = '\n';
	for (int i = 0; i < 80; i++) {
		if (i % 5 == 0) write_all(&nl, 1);
		int c = read_byte(100);
		if (c < 0) continue;
		if (resp && total < respsz - 1) resp[total++] = (char)c;
		if (len < (int)sizeof(acc) - 1) {
			acc[len++] = (char)c;
			acc[len] = 0;
			if (strstr(acc, "BL > ")) {
				if (resp) resp[total] = 0;
				return 0;
			}
		}
	}
	if (resp) resp[total] = 0;
	return -1;
}

static void drain_print(int ms)
{
	int elapsed = 0;
	while (elapsed < ms) {
		int c = read_byte(100);
		elapsed += 100;
		if (c < 0) continue;
		if (c == '\r' || c == '\n' || (c >= 32 && c < 127)) putchar(c);
		fflush(stdout);
	}
}

static int wait_c(int timeout_ms)
{
	int elapsed = 0;
	while (elapsed < timeout_ms) {
		int c = read_byte(200);
		elapsed += 200;
		if (c < 0) continue;
		if (c == 'C') return 0;
		if (c == CAN) return -1;
	}
	return -1;
}

int main(int argc, char **argv)
{
	if (argc < 3) {
		fprintf(stderr, "usage: %s /dev/ttyMSM2 firmware.gbl\n", argv[0]);
		return 1;
	}
	FILE *f = fopen(argv[2], "rb");
	if (!f) { perror("fopen"); return 1; }
	fseek(f, 0, SEEK_END);
	long size = ftell(f);
	fseek(f, 0, SEEK_SET);
	if (size <= 0 || size > 512 * 1024) { fprintf(stderr, "bad firmware size %ld\n", size); return 1; }
	unsigned char *data = malloc((size_t)size);
	if (!data) { fprintf(stderr, "oom\n"); return 1; }
	if (fread(data, 1, (size_t)size, f) != (size_t)size) { fprintf(stderr, "read failed\n"); return 1; }
	fclose(f);
	printf("firmware: %s (%ld bytes, %ld blocks)\n", argv[2], size, (size + 127) / 128);

	if (tty_open(argv[1]) != 0) return 1;

	unsigned char nl = '\n';
	if (write_all(&nl, 1) != 0) return 1;
	if (wait_prompt(NULL, 0) != 0) {
		fprintf(stderr, "no Gecko bootloader prompt\n");
		return 1;
	}
	printf("bootloader prompt detected\n");
	/* Let any in-flight menu reprints settle before selecting the menu item. */
	{
		int quiet_ms = 0;
		while (quiet_ms < 600) {
			if (read_byte(100) < 0) quiet_ms += 100; else quiet_ms = 0;
		}
	}
	unsigned char one = '1';
	if (write_all(&one, 1) != 0) return 1;
	if (wait_c(8000) != 0) {
		fprintf(stderr, "bootloader did not enter XMODEM CRC mode\n");
		return 1;
	}
	printf("XMODEM CRC mode ready\n");

	long blocks = (size + 127) / 128;
	unsigned char pkt[3 + 128 + 2];
	for (long b = 0; b < blocks; b++) {
		unsigned char seq = (unsigned char)((b + 1) & 0xff);
		pkt[0] = SOH;
		pkt[1] = seq;
		pkt[2] = (unsigned char)(0xff - seq);
		memset(pkt + 3, SUB, 128);
		long chunk = size - b * 128;
		if (chunk > 128) chunk = 128;
		memcpy(pkt + 3, data + b * 128, (size_t)chunk);
		uint16_t crc = crc16_xmodem(pkt + 3, 128);
		pkt[131] = (unsigned char)(crc >> 8);
		pkt[132] = (unsigned char)(crc & 0xff);

		int acked = 0;
		for (int tries = 0; tries < 10 && !acked; tries++) {
			if (write_all(pkt, sizeof(pkt)) != 0) return 1;
			int elapsed = 0;
			while (elapsed < 3000) {
				int r = read_byte(200);
				elapsed += 200;
				if (r < 0) continue;
				if (r == ACK) { acked = 1; break; }
				if (r == NAK) break;
				if (r == 'C') continue;
				if (r == CAN) { fprintf(stderr, "cancelled by target at block %ld\n", b + 1); return 1; }
			}
		}
		if (!acked) { fprintf(stderr, "no ACK for block %ld\n", b + 1); return 1; }
		if ((b + 1) % 32 == 0 || b + 1 == blocks) {
			printf("sent %ld/%ld blocks (%ld%%)\n", b + 1, blocks, (b + 1) * 100 / blocks);
			fflush(stdout);
		}
	}

	int eot_acked = 0;
	for (int tries = 0; tries < 10 && !eot_acked; tries++) {
		unsigned char eot = EOT;
		if (write_all(&eot, 1) != 0) return 1;
		int elapsed = 0;
		while (elapsed < 3000) {
			int r = read_byte(200);
			elapsed += 200;
			if (r < 0) continue;
			if (r == ACK) { eot_acked = 1; break; }
			if (r == NAK) break;
			if (r == CAN) { fprintf(stderr, "cancelled at EOT\n"); return 1; }
		}
	}
	if (!eot_acked) { fprintf(stderr, "EOT not ACKed\n"); return 1; }
	printf("EOT ACKed, waiting for bootloader status:\n");
	drain_print(2500);
	printf("\n");
	close(fd);
	return 0;
}
