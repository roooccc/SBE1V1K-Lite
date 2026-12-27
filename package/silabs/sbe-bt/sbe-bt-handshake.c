#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <termios.h>
#include <unistd.h>

static int read_byte(int fd, int timeout_ms)
{
	struct pollfd pfd = { .fd = fd, .events = POLLIN };
	int pr = poll(&pfd, 1, timeout_ms);

	if (pr <= 0)
		return -1;
	if (pfd.revents & (POLLERR | POLLHUP | POLLNVAL))
		return -1;
	if (!(pfd.revents & POLLIN))
		return -1;
	unsigned char c;
	ssize_t n = read(fd, &c, 1);
	if (n == 1)
		return c;
	return -1;
}

static int write_all(int fd, const unsigned char *buf, int len)
{
	int off = 0;
	while (off < len) {
		ssize_t w = write(fd, buf + off, len - off);
		if (w < 0) {
			if (errno == EINTR)
				continue;
			if (errno == EAGAIN || errno == EWOULDBLOCK) {
				struct pollfd pfd = { .fd = fd, .events = POLLOUT };
				if (poll(&pfd, 1, 100) < 0 && errno != EINTR) {
					perror("poll");
					return -1;
				}
				continue;
			}
			perror("write");
			return -1;
		}
		off += (int)w;
	}
	return 0;
}

static int tty_open(const char *dev)
{
	int fd = open(dev, O_RDWR | O_NOCTTY | O_NONBLOCK);
	if (fd < 0) {
		perror("open");
		return -1;
	}
	struct termios tio;
	if (tcgetattr(fd, &tio) != 0) {
		perror("tcgetattr");
		close(fd);
		return -1;
	}
	cfmakeraw(&tio);
	tio.c_cflag |= CLOCAL | CREAD | CRTSCTS;
	tio.c_cflag &= ~HUPCL;
	tio.c_iflag &= ~(IXON | IXOFF | IXANY);
	tio.c_cc[VMIN] = 0;
	tio.c_cc[VTIME] = 0;
	cfsetispeed(&tio, B115200);
	cfsetospeed(&tio, B115200);
	if (tcsetattr(fd, TCSANOW, &tio) != 0) {
		perror("tcsetattr");
		close(fd);
		return -1;
	}
	tcflush(fd, TCIOFLUSH);
	return fd;
}

static int wait_prompt(int fd)
{
	char acc[512];
	int len = 0;
	unsigned char nl = '\n';

	for (int i = 0; i < 80; i++) {
		if (i % 5 == 0 && write_all(fd, &nl, 1) != 0)
			return -1;
		int c = read_byte(fd, 100);
		if (c < 0)
			continue;
		if (len < (int)sizeof(acc) - 1) {
			acc[len++] = (char)c;
			acc[len] = 0;
			if (strstr(acc, "BL > ") != NULL)
				return 0;
		}
	}
	return -1;
}

static void drain_quiet(int fd)
{
	int quiet_ms = 0;
	while (quiet_ms < 600) {
		if (read_byte(fd, 100) < 0)
			quiet_ms += 100;
		else
			quiet_ms = 0;
	}
}

static int wait_readable(int fd, int timeout_ms)
{
	int elapsed = 0;
	while (elapsed < timeout_ms) {
		struct pollfd pfd = { .fd = fd, .events = POLLIN };
		int pr = poll(&pfd, 1, 200);
		if (pr < 0) {
			if (errno == EINTR)
				continue;
			perror("poll");
			return -1;
		}
		if (pr == 0) {
			elapsed += 200;
			continue;
		}
		if (pfd.revents & (POLLERR | POLLHUP | POLLNVAL))
			return -1;
		if (pfd.revents & POLLIN)
			return 0;
		elapsed += 200;
	}
	return -1;
}

int main(int argc, char **argv)
{
	if (argc != 2) {
		fprintf(stderr, "usage: %s <device>\n", argv[0]);
		return 1;
	}
	int fd = tty_open(argv[1]);
	if (fd < 0)
		return 1;

	unsigned char nl = '\n';
	if (write_all(fd, &nl, 1) != 0) {
		close(fd);
		return 1;
	}
	if (wait_prompt(fd) != 0) {
		fprintf(stderr, "no Gecko bootloader prompt\n");
		close(fd);
		return 1;
	}
	drain_quiet(fd);
	unsigned char one = '1';
	if (write_all(fd, &one, 1) != 0) {
		close(fd);
		return 1;
	}
	if (wait_readable(fd, 8000) != 0) {
		fprintf(stderr, "bootloader did not enter XMODEM CRC mode\n");
		close(fd);
		return 1;
	}
	close(fd);
	return 0;
}
