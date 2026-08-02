#include "gps_collar_v1.h"

#include <math.h>
#include <string.h>

static void put_be_i32(uint8_t *p, int32_t v) {
  p[0] = (uint8_t)((v >> 24) & 0xFF);
  p[1] = (uint8_t)((v >> 16) & 0xFF);
  p[2] = (uint8_t)((v >> 8) & 0xFF);
  p[3] = (uint8_t)(v & 0xFF);
}

static void put_be_u16(uint8_t *p, uint16_t v) {
  p[0] = (uint8_t)((v >> 8) & 0xFF);
  p[1] = (uint8_t)(v & 0xFF);
}

static int32_t get_be_i32(const uint8_t *p) {
  return (int32_t)(((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) |
                   (uint32_t)p[3]);
}

static uint16_t get_be_u16(const uint8_t *p) {
  return (uint16_t)(((uint16_t)p[0] << 8) | p[1]);
}

static int32_t encode_deg(double deg) {
  /* Match Elixir: round(deg * 100_000) */
  return (int32_t)llround(deg * 100000.0);
}

size_t gps_collar_v1_encode(const gps_collar_reading_t *reading, uint8_t out[GPS_COLLAR_V1_FRAME_SIZE]) {
  if (!reading || !out) {
    return 0;
  }

  int32_t lat = encode_deg(reading->latitude);
  int32_t lng = encode_deg(reading->longitude);

  double cmps = (double)reading->speed_mps * 100.0;
  if (cmps < 0.0) {
    cmps = 0.0;
  }
  if (cmps > 65535.0) {
    cmps = 65535.0;
  }
  uint16_t speed = (uint16_t)llround(cmps);

  uint8_t batt = reading->battery_pct;
  if (batt > 100) {
    batt = 100;
  }

  uint8_t conf = reading->confidence;
  if (conf > 100) {
    conf = 100;
  }

  put_be_i32(&out[0], lat);
  put_be_i32(&out[4], lng);
  put_be_u16(&out[8], speed);
  out[10] = batt;
  out[11] = reading->behavior;
  out[12] = conf;
  out[13] = reading->stored ? GPS_COLLAR_V1_FLAG_STORED : 0u;

  return GPS_COLLAR_V1_FRAME_SIZE;
}

bool gps_collar_v1_decode(const uint8_t in[GPS_COLLAR_V1_FRAME_SIZE], gps_collar_reading_t *out) {
  if (!in || !out) {
    return false;
  }

  int32_t lat = get_be_i32(&in[0]);
  int32_t lng = get_be_i32(&in[4]);
  uint16_t speed = get_be_u16(&in[8]);

  out->latitude = (double)lat * 1.0e-5;
  out->longitude = (double)lng * 1.0e-5;
  out->speed_mps = (float)speed / 100.0f;
  out->battery_pct = in[10];
  out->behavior = in[11];
  out->confidence = in[12];
  out->stored = (in[13] & GPS_COLLAR_V1_FLAG_STORED) != 0;
  return true;
}

int gps_collar_v1_decode_many(const uint8_t *buf, size_t len, gps_collar_reading_t *out,
                              size_t max_out) {
  if (!buf || len == 0 || (len % GPS_COLLAR_V1_FRAME_SIZE) != 0) {
    return -1;
  }
  size_t n = len / GPS_COLLAR_V1_FRAME_SIZE;
  if (n > max_out) {
    n = max_out;
  }
  for (size_t i = 0; i < n; i++) {
    if (!gps_collar_v1_decode(&buf[i * GPS_COLLAR_V1_FRAME_SIZE], &out[i])) {
      return -1;
    }
  }
  return (int)n;
}

size_t gps_collar_v1_concat(const uint8_t *const *frames, size_t n_frames, uint8_t *out,
                            size_t max_out) {
  if (!frames || !out || n_frames == 0) {
    return 0;
  }
  size_t written = 0;
  for (size_t i = 0; i < n_frames; i++) {
    if (!frames[i]) {
      return 0;
    }
    if (written + GPS_COLLAR_V1_FRAME_SIZE > max_out) {
      break;
    }
    memcpy(&out[written], frames[i], GPS_COLLAR_V1_FRAME_SIZE);
    written += GPS_COLLAR_V1_FRAME_SIZE;
  }
  return written;
}
