#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#define BASE 0x11cb0000UL
#define SIZE 0x1000UL

int main(int argc, char **argv)
{
	int fd = open("/dev/mem", O_RDWR | O_SYNC);
	volatile uint32_t *m;
	int i;

	if (fd < 0) {
		perror("/dev/mem");
		return 1;
	}
	m = mmap(NULL, SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, fd, BASE);
	if (m == MAP_FAILED) {
		perror("mmap");
		return 1;
	}
	if (argc >= 3 && !strcmp(argv[1], "w")) {
		unsigned long off = strtoul(argv[2], NULL, 0);
		uint32_t val = strtoul(argv[3], NULL, 0);
		if (off < SIZE && !(off & 3))
			m[off / 4] = val;
	} else if (argc >= 3 && !strcmp(argv[1], "r")) {
		unsigned long off = strtoul(argv[2], NULL, 0);
		if (off < SIZE && !(off & 3))
			printf("%04lx: %08x\n", off, m[off / 4]);
	} else {
		for (i = 0; i < argc - 1; i++) {
			unsigned long off = strtoul(argv[i + 1], NULL, 0);
			if (off < SIZE && !(off & 3))
				printf("%04lx: %08x\n", off, m[off / 4]);
			else
				printf("%04lx: bad\n", off);
		}
	}
	return 0;
}
