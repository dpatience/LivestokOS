/**
 * Minimal NMEA parser for Neo-6M — RMC + GGA for fix, lat/lng, speed.
 */
#ifndef LIVESTOK_GPS_NMEA_H
#define LIVESTOK_GPS_NMEA_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
  bool valid;
  double latitude;
  double longitude;
  float speed_mps; /**< from RMC knots → m/s */
  uint8_t satellites;
} gps_fix_t;

void gps_nmea_init(void);

/** Feed one byte from UART. Returns true when a sentence completed and was parsed. */
bool gps_nmea_feed(uint8_t byte);

/** Feed a full line (without trailing CR/LF). Returns true if parsed. */
bool gps_nmea_feed_line(const char *line);

/** Latest fix (may be stale — check valid). */
const gps_fix_t *gps_nmea_last_fix(void);

#ifdef __cplusplus
}
#endif

#endif /* LIVESTOK_GPS_NMEA_H */
