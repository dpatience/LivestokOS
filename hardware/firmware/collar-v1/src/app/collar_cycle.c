/**
 * One duty-cycle of the collar: classify → encode → buffer or uplink.
 */
#include "collar_cycle.h"

#include "behavior.h"
#include "deterrent.h"
#include "gps_collar_v1.h"
#include "gps_nmea.h"
#include "storage.h"

#include <string.h>

size_t collar_run_cycle(const collar_ctx_t *ctx) {
  if (!ctx) {
    return 0;
  }

  const gps_fix_t *fix = gps_nmea_last_fix();
  behavior_features_t feat;
  behavior_result_t beh = {.behavior = BEHAVIOR_UNKNOWN, .confidence = 30};

  if (ctx->accel_xyz_g && ctx->accel_samples > 0) {
    behavior_extract_features(ctx->accel_xyz_g, ctx->accel_samples,
                              fix && fix->valid ? fix->speed_mps : 0.0f, fix && fix->valid, &feat);
    beh = behavior_classify(&feat);
  } else if (fix && fix->valid) {
    if (fix->speed_mps > 1.5f) {
      beh.behavior = BEHAVIOR_RUNNING;
      beh.confidence = 70;
    } else if (fix->speed_mps > 0.4f) {
      beh.behavior = BEHAVIOR_WALKING;
      beh.confidence = 70;
    } else {
      beh.behavior = BEHAVIOR_IDLE;
      beh.confidence = 40;
    }
  }

  gps_collar_reading_t reading = {
      .latitude = (fix && fix->valid) ? fix->latitude : 0.0,
      .longitude = (fix && fix->valid) ? fix->longitude : 0.0,
      .speed_mps = (fix && fix->valid) ? fix->speed_mps : 0.0f,
      .battery_pct = ctx->battery_pct,
      .behavior = (uint8_t)beh.behavior,
      .confidence = beh.confidence,
      .stored = !ctx->online,
  };

  uint8_t frame[GPS_COLLAR_V1_FRAME_SIZE];
  if (gps_collar_v1_encode(&reading, frame) == 0) {
    return 0;
  }

  if (!ctx->online) {
    storage_push(frame);
    return 0;
  }

  uint8_t payload[GPS_COLLAR_V1_FRAME_SIZE * 3];
  size_t written = 0;
  (void)storage_pop_concat(payload, sizeof(payload) - GPS_COLLAR_V1_FRAME_SIZE, &written);

  memcpy(&payload[written], frame, GPS_COLLAR_V1_FRAME_SIZE);
  written += GPS_COLLAR_V1_FRAME_SIZE;

  if (ctx->radio_send) {
    ctx->radio_send(LORAWAN_UPLINK_FPORT, payload, written);
  }
  return written;
}
