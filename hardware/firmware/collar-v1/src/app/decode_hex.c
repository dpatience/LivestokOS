/**
 * Decode a gps_collar_v1 hex frame on the host.
 * Usage: ./build/decode_hex FFFECBAE00379718002A57015C01
 */
#include "gps_collar_v1.h"

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int hex_nibble(char c) {
  if (c >= '0' && c <= '9') {
    return c - '0';
  }
  if (c >= 'a' && c <= 'f') {
    return c - 'a' + 10;
  }
  if (c >= 'A' && c <= 'F') {
    return c - 'A' + 10;
  }
  return -1;
}

static int parse_hex(const char *s, uint8_t *out, size_t max) {
  size_t n = 0;
  while (*s) {
    if (isspace((unsigned char)*s)) {
      s++;
      continue;
    }
    int hi = hex_nibble(*s++);
    if (hi < 0 || !*s) {
      return -1;
    }
    int lo = hex_nibble(*s++);
    if (lo < 0) {
      return -1;
    }
    if (n >= max) {
      return -1;
    }
    out[n++] = (uint8_t)((hi << 4) | lo);
  }
  return (int)n;
}

int main(int argc, char **argv) {
  if (argc < 2) {
    fprintf(stderr, "usage: %s <hex-frame>\n", argv[0]);
    return 2;
  }

  uint8_t buf[256];
  int len = parse_hex(argv[1], buf, sizeof(buf));
  if (len < 0 || (len % GPS_COLLAR_V1_FRAME_SIZE) != 0) {
    fprintf(stderr, "invalid hex or length (need multiple of 14 bytes)\n");
    return 1;
  }

  gps_collar_reading_t readings[16];
  int n = gps_collar_v1_decode_many(buf, (size_t)len, readings, 16);
  if (n < 0) {
    fprintf(stderr, "decode failed\n");
    return 1;
  }

  for (int i = 0; i < n; i++) {
    printf("reading[%d]\n", i);
    printf("  lat=%.6f lng=%.6f\n", readings[i].latitude, readings[i].longitude);
    printf("  speed_mps=%.4f battery=%u%%\n", (double)readings[i].speed_mps,
           readings[i].battery_pct);
    printf("  behavior=%u confidence=%u stored=%d\n", readings[i].behavior,
           readings[i].confidence, readings[i].stored ? 1 : 0);
  }
  return 0;
}
