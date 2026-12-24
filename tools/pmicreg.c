#include <errno.h>
#include <fcntl.h>
#include <linux/i2c-dev.h>
#include <linux/i2c.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static int smbus(int fd, char rw, uint8_t cmd, uint8_t *val)
{
	union i2c_smbus_data data;
	struct i2c_smbus_ioctl_data args;

	memset(&data, 0, sizeof(data));
	if (rw == 'r')
		data.byte = 0;
	else
		data.byte = *val;
	args.read_write = (rw == 'r') ? I2C_SMBUS_READ : I2C_SMBUS_WRITE;
	args.command = cmd;
	args.size = I2C_SMBUS_BYTE_DATA;
	args.data = &data;
	if (ioctl(fd, I2C_SMBUS, &args) < 0)
		return -1;
	if (rw == 'r')
		*val = data.byte;
	return 0;
}

int main(int argc, char **argv)
{
	int bus, addr, fd;
	uint8_t reg, val = 0;
	char path[64];

	if (argc < 2) {
		fprintf(stderr,
			"usage: %s <bus> <addr> r <reg> | w <reg> <val> | dump <first> <last>\n",
			argv[0]);
		return 2;
	}
	bus = strtol(argv[1], NULL, 0);
	addr = strtol(argv[2], NULL, 0);
	if (argc < 4)
		return 2;
	snprintf(path, sizeof(path), "/dev/i2c-%d", bus);
	fd = open(path, O_RDWR);
	if (fd < 0) {
		perror(path);
		return 1;
	}
	if (ioctl(fd, I2C_SLAVE_FORCE, addr) < 0) {
		perror("I2C_SLAVE_FORCE");
		return 1;
	}
	if (!strcmp(argv[3], "r") && argc >= 5) {
		reg = strtol(argv[4], NULL, 0);
		if (smbus(fd, 'r', reg, &val) < 0) {
			perror("smbus read");
			return 1;
		}
		printf("%02x\n", val);
	} else if (!strcmp(argv[3], "w") && argc >= 6) {
		reg = strtol(argv[4], NULL, 0);
		val = strtol(argv[5], NULL, 0);
		if (smbus(fd, 'w', reg, &val) < 0) {
			perror("smbus write");
			return 1;
		}
	} else if (!strcmp(argv[3], "dump") && argc >= 6) {
		int first = strtol(argv[4], NULL, 0);
		int last = strtol(argv[5], NULL, 0);
		int i;
		for (i = first; i <= last; i++) {
			if (smbus(fd, 'r', i, &val) < 0) {
				printf("%02x: ERR %s\n", i, strerror(errno));
				break;
			}
			printf("%02x: %02x\n", i, val);
		}
	} else {
		fprintf(stderr, "bad arguments\n");
		return 2;
	}
	close(fd);
	return 0;
}
