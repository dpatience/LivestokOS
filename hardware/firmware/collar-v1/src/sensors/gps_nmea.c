#include "gps_nmea.h"

#include <stdlib.h>
#include <string.h>

#define NMEA_MAX 96

static char s_buf[NMEA_MAX];
static size_t s_len;
static gps_fix_t s_fix;

void gps_nmea_init(void) {
  s_len = 0;
  memset(&s_fix, 0, sizeof(s_fix));
}

const gps_fix_t *gps_nmea_last_fix(void) {
  return &s_fix;
}

/** ddmm.mmmm → decimal degrees */
static double nmea_to_deg(const char *field, char hemi) {
  if (!field || !*field) {
    return 0.0;
  }
  double raw = atof(field);
  int deg = (int)(raw / 100.0);
  double minutes = raw - (deg * 100.0);
  double decimal = (double)deg + minutes / 60.0;
  if (hemi == 'S' || hemi == 'W') {
    decimal = -decimal;
  }
  return decimal;
}

static int split_csv(char *line, char *fields[], int max_fields) {
  int n = 0;
  char *p = line;
  while (n < max_fields) {
    fields[n++] = p;
    char *comma = strchr(p, ',');
    if (!comma) {
      break;
    }
    *comma = '\0';
    p = comma + 1;
  }
  return n;
}

static bool parse_rmc(char *line) {
  /* $GPRMC,hhmmss,A,lat,N,lng,E,speed_knots,... */
  char *fields[16];
  int n = split_csv(line, fields, 16);
  if (n < 8) {
    return false;
  }
  /* fields[0] is $GPRMC or GPRMC */
  if (fields[2][0] != 'A') {
    s_fix.valid = false;
    return true;
  }
  s_fix.latitude = nmea_to_deg(fields[3], fields[4][0]);
  s_fix.longitude = nmea_to_deg(fields[5], fields[6][0]);
  /* 1 knot = 0.514444 m/s */
  s_fix.speed_mps = (float)(atof(fields[7]) * 0.514444);
  s_fix.valid = true;
  return true;
}

static bool parse_gga(char *line) {
  char *fields[16];
  int n = split_csv(line, fields, 16);
  if (n < 8) {
    return false;
  }
  /* quality in fields[6]: 0 = invalid */
  if (fields[6][0] == '0' || fields[6][0] == '\0') {
    return true;
  }
  s_fix.latitude = nmea_to_deg(fields[2], fields[3][0]);
  s_fix.longitude = nmea_to_deg(fields[4], fields[5][0]);
  s_fix.satellites = (uint8_t)atoi(fields[7]);
  s_fix.valid = true;
  return true;
}

bool gps_nmea_feed_line(const char *line) {
  if (!line || !*line) {
    return false;
  }

  char tmp[NMEA_MAX];
  size_t L = strlen(line);
  if (L >= sizeof(tmp)) {
    return false;
  }
  memcpy(tmp, line, L + 1);

  /* Strip checksum */
  char *star = strchr(tmp, '*');
  if (star) {
    *star = '\0';
  }

  const char *type = tmp;
  if (tmp[0] == '$') {
    type = tmp + 1;
  }

  if (strncmp(type, "GPRMC", 5) == 0 || strncmp(type, "GNRMC", 5) == 0) {
    return parse_rmc(tmp);
  }
  if (strncmp(type, "GPGGA", 5) == 0 || strncmp(type, "GNGGA", 5) == 0) {
    return parse_gga(tmp);
  }
  return false;
}

bool gps_nmea_feed(uint8_t byte) {
  if (byte == '\r') {
    return false;
  }
  if (byte == '\n') {
    s_buf[s_len] = '\0';
    bool ok = false;
    if (s_len > 0) {
      ok = gps_nmea_feed_line(s_buf);
    }
    s_len = 0;
    return ok;
  }
  if (s_len + 1 < NMEA_MAX) {
    s_buf[s_len++] = (char)byte;
  } else {
    s_len = 0; /* overflow — resync */
  }
  return false;
}
