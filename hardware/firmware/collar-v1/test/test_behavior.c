#include "behavior.h"

#include <stdio.h>

static int g_fail;

static void expect_eq(const char *name, int got, int exp) {
  if (got != exp) {
    fprintf(stderr, "FAIL %s got=%d exp=%d\n", name, got, exp);
    g_fail++;
  } else {
    printf("PASS %s\n", name);
  }
}

void test_behavior(void) {
  behavior_features_t f = {0};
  f.sample_count = 1000;
  f.speed_mps = 2.0f;
  f.std_mag_g = 0.2f;
  behavior_result_t r = behavior_classify(&f);
  expect_eq("running", r.behavior, BEHAVIOR_RUNNING);

  f.speed_mps = 0.5f;
  r = behavior_classify(&f);
  expect_eq("walking", r.behavior, BEHAVIOR_WALKING);

  f.speed_mps = 0.0f;
  f.std_mag_g = 0.18f;
  f.dominant_freq_hz = 1.0f;
  r = behavior_classify(&f);
  expect_eq("grazing", r.behavior, BEHAVIOR_GRAZING);

  f.std_mag_g = 0.02f;
  f.pct_low_motion = 90.0f;
  f.dominant_freq_hz = 0.0f;
  r = behavior_classify(&f);
  expect_eq("resting", r.behavior, BEHAVIOR_RESTING);

  /* Extract from rest-like samples */
  float xyz[300];
  for (int i = 0; i < 100; i++) {
    xyz[i * 3] = 0.01f;
    xyz[i * 3 + 1] = -0.01f;
    xyz[i * 3 + 2] = 1.0f;
  }
  behavior_features_t feat;
  if (!behavior_extract_features(xyz, 100, 0.0f, true, &feat)) {
    fprintf(stderr, "FAIL extract\n");
    g_fail++;
  } else {
    printf("PASS extract std=%.3f\n", feat.std_mag_g);
  }
}

int test_behavior_failures(void) {
  return g_fail;
}
