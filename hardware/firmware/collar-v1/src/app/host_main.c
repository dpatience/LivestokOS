/**
 * Host-side collar simulator — runs duty cycles without ESP32 hardware.
 * Build: make sim
 */
#include "collar_cycle.h"
#include "deterrent.h"
#include "gps_collar_v1.h"
#include "gps_nmea.h"
#include "storage.h"

#include <stdio.h>
#include <string.h>

static int s_buzzer_calls;
static int s_pulse_calls;
static size_t s_last_uplink_len;
static uint8_t s_last_uplink[64];

static void stub_buzzer(uint32_t on_ms, uint32_t off_ms, uint8_t repeats) {
  (void)on_ms;
  (void)off_ms;
  (void)repeats;
  s_buzzer_calls++;
  printf("  [deterrent] buzzer x%u\n", (unsigned)repeats);
}

static void stub_pulse(uint32_t duration_ms) {
  (void)duration_ms;
  s_pulse_calls++;
  printf("  [deterrent] HV pulse %u ms\n", (unsigned)duration_ms);
}

static void stub_radio(uint8_t fport, const uint8_t *data, size_t len) {
  printf("  [lora] uplink fPort=%u len=%zu hex=", (unsigned)fport, len);
  for (size_t i = 0; i < len && i < 42; i++) {
    printf("%02X", data[i]);
  }
  if (len > 42) {
    printf("...");
  }
  printf("\n");
  if (len <= sizeof(s_last_uplink)) {
    memcpy(s_last_uplink, data, len);
    s_last_uplink_len = len;
  }
}

int main(void) {
  printf("LivestokOS collar-v1 host simulator\n");

  gps_nmea_init();
  storage_init();

  deterrent_hw_t hw = {.buzzer_ms = stub_buzzer, .pulse_ms = stub_pulse};
  deterrent_init(&hw);

  /* Nairobi-ish pasture from test vector 1 */
  gps_nmea_feed_line("$GPRMC,120000,A,0047.358,S,03625.896,E,0.82,0.0,020826,,,A*00");

  float accel[30]; /* 10 samples of ~1g rest */
  for (int i = 0; i < 10; i++) {
    accel[i * 3 + 0] = 0.02f;
    accel[i * 3 + 1] = 0.01f;
    accel[i * 3 + 2] = 0.99f;
  }

  collar_ctx_t ctx = {
      .online = true,
      .battery_pct = 87,
      .accel_xyz_g = accel,
      .accel_samples = 10,
      .radio_send = stub_radio,
  };

  printf("Cycle 1 — online uplink\n");
  size_t n = collar_run_cycle(&ctx);
  printf("  sent %zu bytes\n", n);

  printf("Cycle 2 — offline buffer\n");
  ctx.online = false;
  collar_run_cycle(&ctx);
  collar_run_cycle(&ctx);
  printf("  buffered %zu frames\n", storage_count());

  printf("Cycle 3 — back online (flush)\n");
  ctx.online = true;
  n = collar_run_cycle(&ctx);
  printf("  sent %zu bytes (flush + live)\n", n);

  printf("Downlink return_to_paddock\n");
  uint8_t cmd[] = {0x01};
  int acted = deterrent_handle_downlink(10, cmd, 1);
  printf("  acted cmd=%d buzzer=%d pulse=%d\n", acted, s_buzzer_calls, s_pulse_calls);

  if (s_last_uplink_len >= GPS_COLLAR_V1_FRAME_SIZE && s_buzzer_calls > 0 && s_pulse_calls > 0) {
    printf("OK — simulator smoke passed\n");
    return 0;
  }
  printf("FAIL — unexpected simulator state\n");
  return 1;
}
