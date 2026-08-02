#include "behavior.h"

#include <math.h>
#include <string.h>

static uint8_t clamp_u8(int v, int lo, int hi) {
  if (v < lo) {
    return (uint8_t)lo;
  }
  if (v > hi) {
    return (uint8_t)hi;
  }
  return (uint8_t)v;
}

bool behavior_extract_features(const float *xyz_g, uint16_t sample_count, float speed_mps,
                               bool gps_valid, behavior_features_t *out) {
  if (!xyz_g || !out || sample_count == 0) {
    return false;
  }

  memset(out, 0, sizeof(*out));
  out->sample_count = sample_count;
  out->speed_mps = gps_valid ? speed_mps : -1.0f;

  double sum = 0.0;
  double sum_sq = 0.0;
  uint16_t low = 0;

  for (uint16_t i = 0; i < sample_count; i++) {
    float x = xyz_g[i * 3 + 0];
    float y = xyz_g[i * 3 + 1];
    float z = xyz_g[i * 3 + 2];
    double mag = sqrt((double)x * x + (double)y * y + (double)z * z);
    sum += mag;
    sum_sq += mag * mag;
    if (fabs(mag - 1.0) < 0.05) {
      low++;
    }
  }

  double mean = sum / (double)sample_count;
  double var = (sum_sq / (double)sample_count) - (mean * mean);
  if (var < 0.0) {
    var = 0.0;
  }

  out->mean_mag_g = (float)mean;
  out->std_mag_g = (float)sqrt(var);
  out->pct_low_motion = 100.0f * (float)low / (float)sample_count;
  /* Simple proxy: higher std → higher "motion frequency" guess for tree */
  out->dominant_freq_hz = out->std_mag_g > 0.12f ? 1.0f : (out->std_mag_g > 0.05f ? 0.35f : 0.0f);
  return true;
}

behavior_result_t behavior_classify(const behavior_features_t *f) {
  behavior_result_t r = {.behavior = BEHAVIOR_UNKNOWN, .confidence = 30};

  if (!f || f->sample_count == 0) {
    return r;
  }

  bool gps = f->speed_mps >= 0.0f;
  float speed = gps ? f->speed_mps : 0.0f;

  if (gps && speed > 1.5f) {
    r.behavior = BEHAVIOR_RUNNING;
    r.confidence = 85;
  } else if (gps && speed > 0.4f) {
    r.behavior = BEHAVIOR_WALKING;
    r.confidence = 80;
  } else if (f->std_mag_g > 0.15f && f->dominant_freq_hz >= 0.8f && f->dominant_freq_hz <= 1.5f) {
    r.behavior = BEHAVIOR_GRAZING;
    r.confidence = 70;
  } else if (f->std_mag_g >= 0.05f && f->std_mag_g <= 0.12f && f->dominant_freq_hz >= 0.2f &&
             f->dominant_freq_hz <= 0.5f) {
    r.behavior = BEHAVIOR_RUMINATING;
    r.confidence = 65;
  } else if (f->std_mag_g < 0.05f && f->pct_low_motion > 85.0f) {
    r.behavior = BEHAVIOR_RESTING;
    r.confidence = 60;
  } else if (f->std_mag_g < 0.08f) {
    r.behavior = BEHAVIOR_RESTING;
    r.confidence = 60;
  } else if (f->std_mag_g < 0.12f) {
    r.behavior = BEHAVIOR_IDLE;
    r.confidence = 50;
  } else {
    r.behavior = BEHAVIOR_UNKNOWN;
    r.confidence = 30;
  }

  int conf = r.confidence;
  if (!gps) {
    if (conf > 60) {
      conf = 60;
    }
  }
  if (f->sample_count < 500) {
    if (conf > 40) {
      conf = 40;
    }
  }
  r.confidence = clamp_u8(conf, 0, 100);
  return r;
}
