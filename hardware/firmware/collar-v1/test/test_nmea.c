#include "gps_nmea.h"

#include <math.h>
#include <stdio.h>

static int g_fail;

static void expect_true(const char *name, int cond) {
  if (!cond) {
    fprintf(stderr, "FAIL %s\n", name);
    g_fail++;
  } else {
    printf("PASS %s\n", name);
  }
}

void test_nmea(void) {
  gps_nmea_init();
  /* 1° N, 2° E ≈ 0100.0000,N 00200.0000,E */
  expect_true("rmc", gps_nmea_feed_line("$GPRMC,120000,A,0100.0000,N,00200.0000,E,0.0,0.0,020826,,,A*00"));
  const gps_fix_t *f = gps_nmea_last_fix();
  expect_true("valid", f->valid);
  expect_true("lat", fabs(f->latitude - 1.0) < 1e-4);
  expect_true("lng", fabs(f->longitude - 2.0) < 1e-4);

  gps_nmea_init();
  expect_true("invalid_rmc", gps_nmea_feed_line("$GPRMC,120000,V,0100.0000,N,00200.0000,E,0.0,0.0,020826,,,A*00"));
  expect_true("not_valid", !gps_nmea_last_fix()->valid);
}

int test_nmea_failures(void) {
  return g_fail;
}
