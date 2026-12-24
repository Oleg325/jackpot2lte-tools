#include <errno.h>
#include <fcntl.h>
#include <linux/rtc.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static void print_tm(const char *tag, const struct rtc_time *t)
{
	printf("%s %04d-%02d-%02d %02d:%02d:%02d wday=%d\n", tag,
	       t->tm_year + 1900, t->tm_mon + 1, t->tm_mday,
	       t->tm_hour, t->tm_min, t->tm_sec, t->tm_wday);
}

int main(int argc, char **argv)
{
	const char *dev = argc > 1 ? argv[1] : "/dev/rtc0";
	struct rtc_time tm;
	struct rtc_wkalrm al;
	int fd = open(dev, O_RDONLY);

	if (fd < 0) {
		perror("open");
		return 1;
	}
	memset(&tm, 0, sizeof(tm));
	if (ioctl(fd, RTC_RD_TIME, &tm) < 0)
		perror("RTC_RD_TIME");
	else
		print_tm("time:", &tm);

	memset(&al, 0, sizeof(al));
	if (ioctl(fd, RTC_WKALM_RD, &al) < 0) {
		printf("RTC_WKALM_RD failed: %s\n", strerror(errno));
	} else {
		printf("alarm: enabled=%d pending=%d\n", al.enabled, al.pending);
		print_tm("alarm_time:", &al.time);
	}
	close(fd);
	return 0;
}
