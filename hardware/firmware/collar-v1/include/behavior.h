/**
 * On-collar behavior classifier v0 (rule-based).
 * See hardware/docs/collar-v1/behavior-classifier-v1.md
 */
#ifndef LIVESTOK_BEHAVIOR_H
#define LIVESTOK_BEHAVIOR_H

#include <stdbool.h>
#include <stdint.h>

#include "gps_collar_v1.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
  float mean_mag_g;      /**< mean √(x²+y²+z²) in g */
  float std_mag_g;       /**< std-dev of magnitude */
  float dominant_freq_hz;/**< peak 0.2–2 Hz (0 if unknown) */
  float pct_low_motion;  /**< 0–100 */
  float speed_mps;       /**< GPS ground speed; <0 if no fix */
  uint16_t sample_count;
} behavior_features_t;

typedef struct {
  behavior_code_t behavior;
  uint8_t confidence; /**< 0–100 */
} behavior_result_t;

/** Classify from extracted features. */
behavior_result_t behavior_classify(const behavior_features_t *f);

/**
 * Compute magnitude features from interleaved xyz samples (g).
 * xyz_g length = sample_count * 3.
 */
bool behavior_extract_features(const float *xyz_g, uint16_t sample_count, float speed_mps,
                               bool gps_valid, behavior_features_t *out);

#ifdef __cplusplus
}
#endif

#endif /* LIVESTOK_BEHAVIOR_H */
