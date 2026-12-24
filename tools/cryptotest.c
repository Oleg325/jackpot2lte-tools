#define _GNU_SOURCE
#include <errno.h>
#include <linux/if_alg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

static int open_alg(const char *type, const char *name, int *tfm_out)
{
	int tfm, op;
	struct sockaddr_alg sa;

	memset(&sa, 0, sizeof(sa));
	sa.salg_family = AF_ALG;
	strncpy((char *)sa.salg_type, type, sizeof(sa.salg_type) - 1);
	strncpy((char *)sa.salg_name, name, sizeof(sa.salg_name) - 1);

	tfm = socket(AF_ALG, SOCK_SEQPACKET, 0);
	if (tfm < 0) {
		printf("FAIL socket(%s/%s): %s\n", type, name, strerror(errno));
		return -1;
	}
	if (bind(tfm, (struct sockaddr *)&sa, sizeof(sa)) < 0) {
		printf("FAIL bind(%s/%s): %s\n", type, name, strerror(errno));
		close(tfm);
		return -1;
	}
	op = accept(tfm, NULL, NULL);
	if (op < 0) {
		printf("FAIL accept(%s/%s): %s\n", type, name, strerror(errno));
		close(tfm);
		return -1;
	}
	*tfm_out = tfm;
	return op;
}

static void tohex(const unsigned char *p, size_t n, char *out)
{
	static const char h[] = "0123456789abcdef";
	size_t i;

	for (i = 0; i < n; i++) {
		out[i * 2] = h[p[i] >> 4];
		out[i * 2 + 1] = h[p[i] & 15];
	}
	out[n * 2] = 0;
}

static int set_key(int tfm, const unsigned char *key, size_t len)
{
	if (setsockopt(tfm, SOL_ALG, ALG_SET_KEY, key, len) < 0) {
		printf("FAIL ALG_SET_KEY: %s\n", strerror(errno));
		return -1;
	}
	return 0;
}

static int skcipher(const char *name, const unsigned char *key, size_t keylen,
		    const unsigned char *iv, size_t ivlen,
		    const unsigned char *in, size_t inlen,
		    unsigned char *out, size_t outlen)
{
	int tfm, op;
	struct msghdr msg;
	struct iovec iov;
	char cbuf[256];
	size_t clen = 0;
	struct cmsghdr *cmsg;
	uint32_t algop = ALG_OP_ENCRYPT;
	ssize_t n;

	op = open_alg("skcipher", name, &tfm);
	if (op < 0)
		return -1;
	if (set_key(tfm, key, keylen) < 0)
		return -1;

	memset(&msg, 0, sizeof(msg));
	memset(cbuf, 0, sizeof(cbuf));

	/* operation */
	cmsg = (struct cmsghdr *)cbuf;
	cmsg->cmsg_level = SOL_ALG;
	cmsg->cmsg_type = ALG_SET_OP;
	cmsg->cmsg_len = CMSG_LEN(sizeof(algop));
	memcpy(CMSG_DATA(cmsg), &algop, sizeof(algop));
	clen = CMSG_SPACE(sizeof(algop));

	if (ivlen) {
		struct af_alg_iv *aiv;
		cmsg = (struct cmsghdr *)(cbuf + clen);
		cmsg->cmsg_level = SOL_ALG;
		cmsg->cmsg_type = ALG_SET_IV;
		cmsg->cmsg_len = CMSG_LEN(sizeof(struct af_alg_iv) + ivlen);
		aiv = (struct af_alg_iv *)CMSG_DATA(cmsg);
		aiv->ivlen = ivlen;
		memcpy(aiv->iv, iv, ivlen);
		clen += CMSG_SPACE(sizeof(struct af_alg_iv) + ivlen);
	}

	iov.iov_base = (void *)in;
	iov.iov_len = inlen;
	msg.msg_control = cbuf;
	msg.msg_controllen = clen;
	msg.msg_iov = &iov;
	msg.msg_iovlen = 1;

	if (sendmsg(op, &msg, 0) < 0) {
		printf("FAIL sendmsg(%s): %s\n", name, strerror(errno));
		return -1;
	}
	n = read(op, out, outlen);
	if (n < 0) {
		printf("FAIL read(%s): %s\n", name, strerror(errno));
		return -1;
	}
	close(op);
	close(tfm);
	return (int)n;
}

static int aead_gcm(const unsigned char *key, size_t keylen,
		    const unsigned char *iv, size_t ivlen,
		    const unsigned char *in, size_t inlen,
		    unsigned char *out, size_t outlen)
{
	int tfm, op;
	struct sockaddr_alg sa;
	struct msghdr msg;
	struct iovec iov;
	char cbuf[256];
	size_t clen = 0;
	struct cmsghdr *cmsg;
	uint32_t algop = ALG_OP_ENCRYPT;
	uint32_t assoclen = 0;
	int authsize = 16;
	ssize_t n;
	const char *name = "gcm(aes)";

	memset(&sa, 0, sizeof(sa));
	sa.salg_family = AF_ALG;
	strncpy((char *)sa.salg_type, "aead", sizeof(sa.salg_type) - 1);
	strncpy((char *)sa.salg_name, name, sizeof(sa.salg_name) - 1);
	tfm = socket(AF_ALG, SOCK_SEQPACKET, 0);
	if (tfm < 0 || bind(tfm, (struct sockaddr *)&sa, sizeof(sa)) < 0) {
		printf("FAIL bind(aead/%s): %s\n", name, strerror(errno));
		return -1;
	}
	if (set_key(tfm, key, keylen) < 0)
		return -1;
	/* Must be set before accept: ALG_SET_AEAD_AUTHSIZE is rejected on a
	 * connected operation socket, and the op socket inherits authsize. */
	/* The AF_ALG API takes the tag size as optlen, not from optval. */
	if (setsockopt(tfm, SOL_ALG, ALG_SET_AEAD_AUTHSIZE, &authsize, authsize) < 0) {
		printf("FAIL ALG_SET_AEAD_AUTHSIZE: %s\n", strerror(errno));
		return -1;
	}
	op = accept(tfm, NULL, NULL);
	if (op < 0) {
		printf("FAIL accept(aead/%s): %s\n", name, strerror(errno));
		return -1;
	}

	memset(&msg, 0, sizeof(msg));
	memset(cbuf, 0, sizeof(cbuf));
	cmsg = (struct cmsghdr *)cbuf;
	cmsg->cmsg_level = SOL_ALG;
	cmsg->cmsg_type = ALG_SET_OP;
	cmsg->cmsg_len = CMSG_LEN(sizeof(algop));
	memcpy(CMSG_DATA(cmsg), &algop, sizeof(algop));
	clen = CMSG_SPACE(sizeof(algop));

	cmsg = (struct cmsghdr *)(cbuf + clen);
	cmsg->cmsg_level = SOL_ALG;
	cmsg->cmsg_type = ALG_SET_AEAD_ASSOCLEN;
	cmsg->cmsg_len = CMSG_LEN(sizeof(assoclen));
	memcpy(CMSG_DATA(cmsg), &assoclen, sizeof(assoclen));
	clen += CMSG_SPACE(sizeof(assoclen));

	{
		struct af_alg_iv *aiv;
		cmsg = (struct cmsghdr *)(cbuf + clen);
		cmsg->cmsg_level = SOL_ALG;
		cmsg->cmsg_type = ALG_SET_IV;
		cmsg->cmsg_len = CMSG_LEN(sizeof(struct af_alg_iv) + ivlen);
		aiv = (struct af_alg_iv *)CMSG_DATA(cmsg);
		aiv->ivlen = ivlen;
		memcpy(aiv->iv, iv, ivlen);
		clen += CMSG_SPACE(sizeof(struct af_alg_iv) + ivlen);
	}

	iov.iov_base = (void *)in;
	iov.iov_len = inlen;
	msg.msg_control = cbuf;
	msg.msg_controllen = clen;
	msg.msg_iov = &iov;
	msg.msg_iovlen = 1;

	if (sendmsg(op, &msg, 0) < 0) {
		printf("FAIL sendmsg(gcm): %s\n", strerror(errno));
		return -1;
	}
	n = recv(op, out, outlen, MSG_DONTWAIT);
	if (n < 0) {
		printf("FAIL recv(gcm): %s\n", strerror(errno));
		return -1;
	}
	close(op);
	close(tfm);
	return (int)n;
}

static int hash_test(const char *name, const unsigned char *key, size_t keylen,
		     const char *msg, size_t msglen,
		     unsigned char *out, size_t outlen)
{
	int tfm, op;
	struct sockaddr_alg sa;
	ssize_t n;

	memset(&sa, 0, sizeof(sa));
	sa.salg_family = AF_ALG;
	strncpy((char *)sa.salg_type, "hash", sizeof(sa.salg_type) - 1);
	strncpy((char *)sa.salg_name, name, sizeof(sa.salg_name) - 1);
	tfm = socket(AF_ALG, SOCK_SEQPACKET, 0);
	if (tfm < 0 || bind(tfm, (struct sockaddr *)&sa, sizeof(sa)) < 0) {
		printf("FAIL bind(hash/%s): %s\n", name, strerror(errno));
		return -1;
	}
	if (key && set_key(tfm, key, keylen) < 0)
		return -1;
	op = accept(tfm, NULL, NULL);
	if (op < 0) {
		printf("FAIL accept(hash/%s): %s\n", name, strerror(errno));
		return -1;
	}
	if (write(op, msg, msglen) != (ssize_t)msglen) {
		printf("FAIL write(%s): %s\n", name, strerror(errno));
		return -1;
	}
	n = read(op, out, outlen);
	if (n < 0) {
		printf("FAIL read(%s): %s\n", name, strerror(errno));
		return -1;
	}
	close(op);
	close(tfm);
	return (int)n;
}

static int rng_test(const char *name, unsigned char *out, size_t outlen)
{
	int tfm, op;
	struct sockaddr_alg sa;
	unsigned char seed[48];
	ssize_t n;
	int i;

	memset(&sa, 0, sizeof(sa));
	sa.salg_family = AF_ALG;
	strncpy((char *)sa.salg_type, "rng", sizeof(sa.salg_type) - 1);
	strncpy((char *)sa.salg_name, name, sizeof(sa.salg_name) - 1);
	tfm = socket(AF_ALG, SOCK_SEQPACKET, 0);
	if (tfm < 0 || bind(tfm, (struct sockaddr *)&sa, sizeof(sa)) < 0) {
		printf("FAIL bind(rng/%s): %s\n", name, strerror(errno));
		return -1;
	}
	/* DRBG-backed RNGs must be seeded before accept. */
	for (i = 0; i < (int)sizeof(seed); i++)
		seed[i] = (unsigned char)(i * 7 + 3);
	if (setsockopt(tfm, SOL_ALG, ALG_SET_KEY, seed, sizeof(seed)) < 0) {
		printf("FAIL seed rng/%s: %s\n", name, strerror(errno));
		return -1;
	}
	op = accept(tfm, NULL, NULL);
	if (op < 0) {
		printf("FAIL accept(rng/%s): %s\n", name, strerror(errno));
		return -1;
	}
	n = read(op, out, outlen);
	if (n < 0) {
		printf("FAIL read rng %s: %s\n", name, strerror(errno));
		return -1;
	}
	close(op);
	close(tfm);
	return (int)n;
}

int main(void)
{
	unsigned char key64[64], key32[32], key16[16] = {0}, iv16[16], iv12[12] = {0};
	unsigned char ecb_in[16], ecb_out[16], out[64];
	unsigned char pt0[16] = {0};
	char hex[160];
	int n, ok = 0, fail = 0;
	const char *ecb_want = "8ea2b7ca516745bfeafc49904b496089";
	const char *sha_want = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";
	const char *gcm_want = "0388dace60b6a392f328c2b971b2fe78ab6e47d42cec13bdf53a67b21257bddf";
	int i;

	setvbuf(stdout, NULL, _IONBF, 0);
	for (i = 0; i < 64; i++)
		key64[i] = i;
	for (i = 0; i < 32; i++)
		key32[i] = i;
	for (i = 0; i < 16; i++) {
		ecb_in[i] = (i * 0x11) & 0xff;
		iv16[i] = i;
	}

	n = skcipher("ecb(aes)", key32, 32, NULL, 0, ecb_in, 16, ecb_out, 16);
	tohex(ecb_out, 16, hex);
	if (n == 16 && !strcmp(hex, ecb_want)) { printf("PASS skcipher ecb(aes) %s\n", hex); ok++; }
	else { printf("FAIL skcipher ecb(aes) n=%d %s\n", n, hex); fail++; }

	n = skcipher("cbc(aes)", key32, 32, iv16, 16, ecb_in, 16, out, 16);
	tohex(out, 16, hex);
	if (n == 16) { printf("PASS skcipher cbc(aes) %s\n", hex); ok++; }
	else { printf("FAIL skcipher cbc(aes) n=%d\n", n); fail++; }

	n = skcipher("xts(aes)", key64, 64, iv16, 16, ecb_in, 16, out, 16);
	tohex(out, 16, hex);
	if (n == 16) { printf("PASS skcipher xts(aes) %s\n", hex); ok++; }
	else { printf("FAIL skcipher xts(aes) n=%d\n", n); fail++; }

	n = aead_gcm(key16, 16, iv12, 12, pt0, 16, out, 32);
	tohex(out, 32, hex);
	if (n == 32 && !strcmp(hex, gcm_want)) { printf("PASS aead gcm(aes) %s\n", hex); ok++; }
	else { printf("FAIL aead gcm(aes) n=%d %s\n", n, hex); fail++; }

	n = hash_test("sha256", NULL, 0, "abc", 3, out, 32);
	tohex(out, 32, hex);
	if (n == 32 && !strcmp(hex, sha_want)) { printf("PASS hash sha256 %s\n", hex); ok++; }
	else { printf("FAIL hash sha256 n=%d %s\n", n, hex); fail++; }

	n = hash_test("sha1", NULL, 0, "abc", 3, out, 20);
	tohex(out, 20, hex);
	if (n == 20) { printf("PASS hash sha1 %s\n", hex); ok++; }
	else { printf("FAIL hash sha1 n=%d\n", n); fail++; }

	n = hash_test("hmac(sha256)", (const unsigned char *)"key", 3,
		      "abc", 3, out, 32);
	tohex(out, 32, hex);
	if (n == 32) { printf("PASS hash hmac(sha256) %s\n", hex); ok++; }
	else { printf("FAIL hash hmac(sha256) n=%d\n", n); fail++; }

	n = rng_test("stdrng", out, 32);
	tohex(out, 32, hex);
	if (n == 32) { printf("PASS rng stdrng %s\n", hex); ok++; }
	else { printf("FAIL rng stdrng n=%d\n", n); fail++; }

	printf("RESULT ok=%d fail=%d\n", ok, fail);
	return fail ? 1 : 0;
}
