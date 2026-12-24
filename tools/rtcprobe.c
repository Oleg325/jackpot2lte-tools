#include <errno.h>
#include <fcntl.h>
#include <linux/i2c-dev.h>
#include <linux/i2c.h>
#include <linux/rtc.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

static int fd;

static int rd(uint8_t reg, uint8_t *val)
{
	union i2c_smbus_data data;
	struct i2c_smbus_ioctl_data args = {
		.read_write = I2C_SMBUS_READ, .command = reg,
		.size = I2C_SMBUS_BYTE_DATA, .data = &data,
	};

	if (ioctl(fd, I2C_SMBUS, &args) < 0)
		return -1;
	*val = data.byte;
	return 0;
}

static int wr(uint8_t reg, uint8_t val)
{
	union i2c_smbus_data data = { .byte = val };
	struct i2c_smbus_ioctl_data args = {
		.read_write = I2C_SMBUS_WRITE, .command = reg,
		.size = I2C_SMBUS_BYTE_DATA, .data = &data,
	};

	return ioctl(fd, I2C_SMBUS, &args);
}

static int block_rd(uint8_t reg, uint8_t *out, int len)
{
	union i2c_smbus_data data;
	struct i2c_smbus_ioctl_data args = {
		.read_write = I2C_SMBUS_READ, .command = reg,
		.size = I2C_SMBUS_I2C_BLOCK_DATA, .data = &data,
	};
	int i;

	memset(&data, 0, sizeof(data));
	data.block[0] = len;
	if (ioctl(fd, I2C_SMBUS, &args) < 0)
		return -1;
	for (i = 0; i < len; i++)
		out[i] = data.block[i + 1];
	return len;
}

static void show(const char *tag, const uint8_t *b, int n, int off)
{
	time_t t = time(NULL);
	struct tm *tm = gmtime(&t);
	int i;

	printf("%s sys=%02d:%02d:%02d regs[%d..%d]:", tag, tm->tm_hour, tm->tm_min,
	       tm->tm_sec, off, off + n - 1);
	for (i = 0; i < n; i++)
		printf(" %02x", b[i]);
	printf("\n");
}

int main(int argc, char **argv)
{
	uint8_t b[8], v;
	int i, n;

	if (argc < 2)
		return 2;
	fd = open("/dev/i2c-0", O_RDWR);
	if (fd < 0) {
		perror("open");
		return 1;
	}
	if (ioctl(fd, I2C_SLAVE_FORCE, 2) < 0) {
		perror("slave");
		return 1;
	}

	if (!strcmp(argv[1], "bytes")) {
		n = 7;
		for (i = 0; i < n; i++)
			rd(5 + i, &b[i]);
		show("bytes", b, n, 5);
	} else if (!strcmp(argv[1], "withms")) {
		n = 8;
		for (i = 0; i < n; i++)
			rd(4 + i, &b[i]);
		show("withms", b, n, 4);
	} else if (!strcmp(argv[1], "block5")) {
		n = block_rd(5, b, 7);
		if (n < 0) perror("block5"); else show("block5", b, n, 5);
	} else if (!strcmp(argv[1], "block4")) {
		n = block_rd(4, b, 8);
		if (n < 0) perror("block4"); else show("block4", b, n, 4);
	} else if (!strcmp(argv[1], "rudr")) {
		uint8_t r[4] = {0};
		time_t t = time(NULL);
		struct tm *tm = gmtime(&t);

		rd(2, &v);
		printf("rudr start sys=%02d:%02d:%02d udr=%02x\n", tm->tm_hour,
		       tm->tm_min, tm->tm_sec, v);
		wr(2, v | 1);
		rd(2, &r[0]);
		usleep(1000);
		rd(2, &r[1]);
		usleep(4000);
		rd(2, &r[2]);
		usleep(10000);
		rd(2, &r[3]);
		for (i = 0; i < 7; i++)
			rd(5 + i, &b[i]);
		printf("rudr after: %02x %02x %02x %02x\n", r[0], r[1], r[2], r[3]);
		show("rudr", b, 7, 5);
	} else if (!strcmp(argv[1], "ioctl")) {
		int rfd = open("/dev/rtc0", O_RDONLY);
		struct rtc_time rt;
		time_t t = time(NULL);
		struct tm *tm = gmtime(&t);
		int ret = ioctl(rfd, RTC_RD_TIME, &rt);
		printf("ioctl sys=%02d:%02d:%02d ret=%d ", tm->tm_hour, tm->tm_min, tm->tm_sec, ret);
		if (!ret)
			printf("rtc=%02d:%02d:%02d\n", rt.tm_hour, rt.tm_min, rt.tm_sec);
		else
			printf("err=%s\n", strerror(errno));
	} else if (!strcmp(argv[1], "alarm")) {
		uint8_t a[7];
		for (i = 0; i < 7; i++)
			rd(12 + i, &a[i]);
		show("alarm", a, 7, 12);
	}
	close(fd);
	return 0;
}
