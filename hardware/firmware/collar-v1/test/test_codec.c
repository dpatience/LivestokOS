#include "gps_collar_v1.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

static int g_fail;

static void expect_mem(const char *name, const uint8_t *got, const uint8_t *exp, size_t n) {
  if (memcmp(got, exp, n) != 0) {
    fprintf(stderr, "FAIL %s\n  got:", name);
    for (size_t i = 0; i < n; i++) {
      fprintf(stderr, " %02X", got[i]);
    }
    fprintf(stderr, "\n  exp:");
    for (size_t i = 0; i < n; i++) {
      fprintf(stderr, " %02X", exp[i]);
    }
    fprintf(stderr, "\n");
    g_fail++;
  } else {
    printf("PASS %s\n", name);
  }
}

static void expect_true(const char *name, int cond) {
  if (!cond) {
    fprintf(stderr, "FAIL %s\n", name);
    g_fail++;
  } else {
    printf("PASS %s\n", name);
  }
}

void test_codec(void) {
  /* Vector 1 — from hardware/docs/collar-v1/test-vectors.md */
  const uint8_t v1[] = {0xFF, 0xFE, 0xCB, 0xAE, 0x00, 0x37, 0x97, 0x18,
                        0x00, 0x2A, 0x57, 0x01, 0x5C, 0x01};
  gps_collar_reading_t r1 = {
      .latitude = -0.78930,
      .longitude = 36.43160,
      .speed_mps = 0.42f,
      .battery_pct = 87,
      .behavior = BEHAVIOR_GRAZING,
      .confidence = 92,
      .stored = true,
  };
  uint8_t out[GPS_COLLAR_V1_FRAME_SIZE];
  expect_true("encode_v1_len", gps_collar_v1_encode(&r1, out) == GPS_COLLAR_V1_FRAME_SIZE);
  expect_mem("encode_vector1", out, v1, sizeof(v1));

  gps_collar_reading_t d1;
  expect_true("decode_v1", gps_collar_v1_decode(v1, &d1));
  expect_true("decode_v1_lat", fabs(d1.latitude - (-0.78930)) < 1e-5);
  expect_true("decode_v1_lng", fabs(d1.longitude - 36.43160) < 1e-5);
  expect_true("decode_v1_speed", fabs(d1.speed_mps - 0.42f) < 1e-4);
  expect_true("decode_v1_batt", d1.battery_pct == 87);
  expect_true("decode_v1_beh", d1.behavior == BEHAVIOR_GRAZING);
  expect_true("decode_v1_conf", d1.confidence == 92);
  expect_true("decode_v1_stored", d1.stored);

  /* Vector 2 */
  const uint8_t v2[] = {0x00, 0x01, 0x86, 0xA0, 0x00, 0x03, 0x0D, 0x40,
                        0x00, 0x00, 0x32, 0x04, 0x50, 0x00};
  gps_collar_reading_t r2 = {
      .latitude = 1.0,
      .longitude = 2.0,
      .speed_mps = 0.0f,
      .battery_pct = 50,
      .behavior = BEHAVIOR_RESTING,
      .confidence = 80,
      .stored = false,
  };
  expect_true("encode_v2_len", gps_collar_v1_encode(&r2, out) == GPS_COLLAR_V1_FRAME_SIZE);
  expect_mem("encode_vector2", out, v2, sizeof(v2));

  /* Vector 3 — concat */
  uint8_t cat[42];
  const uint8_t *frames[3] = {v2, v2, v2};
  expect_true("concat3", gps_collar_v1_concat(frames, 3, cat, sizeof(cat)) == 42);
  gps_collar_reading_t many[3];
  expect_true("decode_many3", gps_collar_v1_decode_many(cat, 42, many, 3) == 3);
  expect_true("decode_many_beh", many[0].behavior == BEHAVIOR_RESTING &&
                                     many[2].behavior == BEHAVIOR_RESTING);

  /* Vector 4 — invalid */
  uint8_t bad[] = {1, 2, 3};
  expect_true("reject_bad_len", gps_collar_v1_decode_many(bad, 3, many, 3) == -1);

  /* Edge: equator */
  gps_collar_reading_t rz = {0};
  gps_collar_v1_encode(&rz, out);
  const uint8_t zeros[14] = {0};
  expect_mem("encode_zero", out, zeros, 14);
}

int test_codec_failures(void) {
  return g_fail;
}
