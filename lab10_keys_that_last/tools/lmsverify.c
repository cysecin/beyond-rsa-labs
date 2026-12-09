/* Lab 10, Phase C: verify an LMS firmware signature the way a device would, with Mbed TLS.
 * Usage: lmsverify <pubkey> <signature> <image> [rounds]
 * Accepts plain LMS (56-byte key, 1,452-byte signature) or one-level HSS from pyhsslms (4 more bytes each).
 * Mbed TLS supports only LMS_SHA256_M32_H10 with LMOTS_SHA256_N32_W8. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <mbedtls/build_info.h>
#include <mbedtls/version.h>
#include <mbedtls/lms.h>
#include <psa/crypto.h>
static unsigned char *readf(const char *p, size_t *n) {
  FILE *f = fopen(p, "rb"); if (!f) { perror(p); exit(2); }
  fseek(f, 0, SEEK_END); long l = ftell(f); fseek(f, 0, SEEK_SET);
  unsigned char *b = malloc(l ? l : 1); if (fread(b, 1, l, f) != (size_t) l) { perror("read"); exit(2); }
  fclose(f); *n = (size_t) l; return b; }
int main(int argc, char **argv) {
  if (argc < 4) { fprintf(stderr, "usage: lmsverify pub sig image [rounds]\n"); return 2; }
  size_t pn, sn, mn; unsigned char *pub = readf(argv[1], &pn), *sig = readf(argv[2], &sn), *img = readf(argv[3], &mn);
  int rounds = argc > 4 ? atoi(argv[4]) : 1; if (rounds < 1) rounds = 1;
  if (psa_crypto_init() != PSA_SUCCESS) { printf("psa_crypto_init failed\n"); return 2; }
  const size_t PL = MBEDTLS_LMS_PUBLIC_KEY_LEN(MBEDTLS_LMS_SHA256_M32_H10);
  const size_t SL = MBEDTLS_LMS_SIG_LEN(MBEDTLS_LMS_SHA256_M32_H10, MBEDTLS_LMOTS_SHA256_N32_W8);
  const unsigned char *p = pub, *s = sig; size_t pl = pn, sl = sn; int hss = 0;
  if (pn == PL + 4) { p += 4; pl -= 4; hss = 1; }   /* HSS: u32 L (=1) then the LMS public key */
  if (sn == SL + 4) { s += 4; sl -= 4; hss = 1; }   /* HSS: u32 Nspk (=0) then the LMS signature */
  unsigned q = ((unsigned) s[0] << 24) | (s[1] << 16) | (s[2] << 8) | s[3];
  mbedtls_lms_public_t ctx; mbedtls_lms_public_init(&ctx);
  int r = mbedtls_lms_import_public_key(&ctx, p, pl);
  if (r) { printf("%s: public key not accepted (-0x%04x), Mbed TLS %s\n", argv[1], -r, MBEDTLS_VERSION_STRING); return 1; }
  struct timespec a, b; clock_gettime(CLOCK_MONOTONIC, &a);
  for (int i = 0; i < rounds; i++) { r = mbedtls_lms_verify(&ctx, img, mn, s, sl); if (r) break; }
  clock_gettime(CLOCK_MONOTONIC, &b);
  double us = ((b.tv_sec - a.tv_sec) * 1e9 + (b.tv_nsec - a.tv_nsec)) / 1e3 / rounds;
  printf("%s: %s%s, one-time key q=%u, Mbed TLS %s, image %zu bytes, %.1f us per check (%d rounds)\n", argv[2],
         r == 0 ? "VALID" : "INVALID", r ? "" : (hss ? " (HSS, 1 level)" : ""), q, MBEDTLS_VERSION_STRING, mn, us, rounds);
  if (r) printf("  mbedtls_lms_verify returned -0x%04x\n", -r);
  mbedtls_lms_public_free(&ctx); return r == 0 ? 0 : 1; }
