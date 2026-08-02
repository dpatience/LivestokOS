/**
 * LivestokOS GPS collar v1 binary codec.
 * Wire format must match backend Ingest.Codec.GpsCollarV1.
 */
#ifndef LIVESTOK_GPS_COLLAR_V1_H
#define LIVESTOK_GPS_COLLAR_V1_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define GPS_COLLAR_V1_FRAME_SIZE 14
#define GPS_COLLAR_V1_FLAG_STORED 0x01u

typedef enum {
  BEHAVIOR_UNKNOWN = 0,
  BEHAVIOR_GRAZING = 1,
  BEHAVIOR_RUMINATING = 2,
  BEHAVIOR_WALKING = 3,
  BEHAVIOR_RESTING = 4,
  BEHAVIOR_IDLE = 5,
  BEHAVIOR_RUNNING = 6
} behavior_code_t;

typedef struct {
  double latitude;         /**< degrees */
  double longitude;        /**< degrees */
  float speed_mps;         /**< metres per second */
  uint8_t battery_pct;     /**< 0–100 */
  uint8_t behavior;        /**< behavior_code_t */
  uint8_t confidence;      /**< 0–100 */
  bool stored;             /**< offline / buffered reading */
} gps_collar_reading_t;

/**
 * Encode one reading into a 14-byte big-endian frame.
 * Returns GPS_COLLAR_V1_FRAME_SIZE on success, 0 on null args.
 */
size_t gps_collar_v1_encode(const gps_collar_reading_t *reading, uint8_t out[GPS_COLLAR_V1_FRAME_SIZE]);

/**
 * Decode one 14-byte frame. Returns true on success.
 */
bool gps_collar_v1_decode(const uint8_t in[GPS_COLLAR_V1_FRAME_SIZE], gps_collar_reading_t *out);

/**
 * Decode a buffer of concatenated frames (length must be multiple of 14).
 * Writes up to max_out readings; returns count, or -1 on invalid length.
 */
int gps_collar_v1_decode_many(const uint8_t *buf, size_t len, gps_collar_reading_t *out,
                              size_t max_out);

/**
 * Concatenate frames into uplink payload. Returns bytes written, or 0 on error.
 * Caps at max_out (caller should keep LoRa airtime limits in mind).
 */
size_t gps_collar_v1_concat(const uint8_t *const *frames, size_t n_frames, uint8_t *out,
                            size_t max_out);

#ifdef __cplusplus
}
#endif

#endif /* LIVESTOK_GPS_COLLAR_V1_H */
