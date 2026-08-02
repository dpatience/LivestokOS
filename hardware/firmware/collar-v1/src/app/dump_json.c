/**
 * Emit a telemetry JSON body for POST /api/telemetry/ingest (no LoRaWAN).
 * Usage: ./build/dump_json [serial]
 */
#include "behavior.h"
#include "collar_cycle.h"
#include "gps_collar_v1.h"
#include "gps_nmea.h"
#include "storage.h"

#include <stdio.h>
#include <string.h>
#include <time.h>

static void print_hex(FILE *fp, const uint8_t *b, size_t n) {
  for (size_t i = 0; i < n; i++) {
    fprintf(fp, "%02X", b[i]);
  }
}

int main(int argc, char **argv) {
  const char *serial = (argc > 1) ? argv[1] : "COLLAR-HOST-SIM-001";

  gps_nmea_init();
  storage_init();

  /* Match golden vector 1 location (Nairobi-ish pasture) */
  gps_nmea_feed_line("$GPRMC,120000,A,0047.358,S,03625.896,E,0.82,0.0,020826,,,A*00");

  float accel[300];
  for (int i = 0; i < 100; i++) {
    accel[i * 3 + 0] = 0.05f;
    accel[i * 3 + 1] = 0.08f;
    accel[i * 3 + 2] = 0.95f;
  }

  const gps_fix_t *fix = gps_nmea_last_fix();
  behavior_features_t feat;
  behavior_extract_features(accel, 100, fix->speed_mps, fix->valid, &feat);
  behavior_result_t beh = behavior_classify(&feat);

  gps_collar_reading_t reading = {
      .latitude = fix->valid ? fix->latitude : -0.78930,
      .longitude = fix->valid ? fix->longitude : 36.43160,
      .speed_mps = fix->valid ? fix->speed_mps : 0.42f,
      .battery_pct = 87,
      .behavior = (uint8_t)beh.behavior,
      .confidence = beh.confidence,
      .stored = false,
  };

  uint8_t frame[GPS_COLLAR_V1_FRAME_SIZE];
  gps_collar_v1_encode(&reading, frame);

  /* ISO-ish UTC timestamp */
  time_t now = time(NULL);
  struct tm *tm = gmtime(&now);
  char ts[40];
  if (!tm) {
    snprintf(ts, sizeof(ts), "1970-01-01T00:00:00Z");
  } else {
    strftime(ts, sizeof(ts), "%Y-%m-%dT%H:%M:%SZ", tm);
  }

  const char *label = "unknown";
  switch (reading.behavior) {
    case BEHAVIOR_GRAZING:
      label = "grazing";
      break;
    case BEHAVIOR_RUMINATING:
      label = "ruminating";
      break;
    case BEHAVIOR_WALKING:
      label = "walking";
      break;
    case BEHAVIOR_RESTING:
      label = "resting";
      break;
    case BEHAVIOR_IDLE:
      label = "idle";
      break;
    case BEHAVIOR_RUNNING:
      label = "running";
      break;
    default:
      break;
  }

  /* Human-readable sidecar on stderr (stdout stays pure JSON for curl) */
  fprintf(stderr, "frame_hex=");
  print_hex(stderr, frame, GPS_COLLAR_V1_FRAME_SIZE);
  fprintf(stderr, "\nbehavior=%s confidence=%u\n", label, reading.confidence);

  /* JWT telemetry ingest body (decoded fields — no LoRa needed) */
  printf("{\n");
  printf("  \"serial\": \"%s\",\n", serial);
  printf("  \"hardware_type\": \"gps_collar\",\n");
  printf("  \"reading\": {\n");
  printf("    \"timestamp\": \"%s\",\n", ts);
  printf("    \"latitude\": %.6f,\n", reading.latitude);
  printf("    \"longitude\": %.6f,\n", reading.longitude);
  printf("    \"speed_mps\": %.4f,\n", (double)reading.speed_mps);
  printf("    \"battery_level\": %u,\n", reading.battery_pct);
  printf("    \"activity\": \"%s\",\n", label);
  printf("    \"behavior_label\": \"%s\",\n", label);
  printf("    \"behavior_confidence\": %.2f,\n", reading.confidence / 100.0);
  printf("    \"source\": \"gps_collar\",\n");
  printf("    \"data\": {\n");
  printf("      \"frame_hex\": \"");
  print_hex(stdout, frame, GPS_COLLAR_V1_FRAME_SIZE);
  printf("\",\n");
  printf("      \"transport\": \"host_dump_no_lorawan\"\n");
  printf("    }\n");
  printf("  }\n");
  printf("}\n");

  return 0;
}
