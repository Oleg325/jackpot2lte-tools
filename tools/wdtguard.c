#include <errno.h>
#include <fcntl.h>
#include <linux/watchdog.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

/*
 * Hardware-watchdog guard for risky tests.
 * Opens /dev/watchdog, sets timeout, pets it once a second. When the stop
 * file appears (or after max seconds) it disarms with the magic 'V'.
 * If the test hangs the kernel, petting stops and the SoC resets after
 * the timeout.
 */
int main(int argc, char **argv)
{
	int timeout = argc > 1 ? atoi(argv[1]) : 20;
	int maxs = argc > 2 ? atoi(argv[2]) : 60;
	const char *stop = argc > 3 ? argv[3] : "/tmp/wdt_stop";
	int fd, i;
	char buf[8];

	fd = open("/dev/watchdog", O_WRONLY);
	if (fd < 0) {
		perror("open /dev/watchdog");
		return 1;
	}
	if (ioctl(fd, WDIOC_SETTIMEOUT, &timeout) < 0)
		perror("WDIOC_SETTIMEOUT");
	printf("guard started timeout=%d max=%d\n", timeout, maxs);
	fflush(stdout);

	for (i = 0; i < maxs; i++) {
		if (access(stop, F_OK) == 0)
			break;
		if (ioctl(fd, WDIOC_KEEPALIVE, 0) < 0)
			perror("KEEPALIVE");
		usleep(1000000);
		if (access(stop, F_OK) == 0)
			break;
	}
	buf[0] = 'V';
	if (write(fd, buf, 1) < 0)
		perror("write V");
	close(fd);
	printf("guard stopped after %d s\n", i);
	fflush(stdout);
	return 0;
}
