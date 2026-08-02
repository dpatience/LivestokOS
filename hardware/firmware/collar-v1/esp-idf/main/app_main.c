/**
 * ESP-IDF entry — Heltec WiFi LoRa 32 V3.
 *
 * Phase A (this file): boots, runs collar cycle with stub radio, logs frames.
 * Phase B (next): wire UART GPS, I2C ADXL345, Semtech LoRaWAN stack, deep sleep.
 */
#include "board.h"
#include "collar_cycle.h"
#include "deterrent.h"
#include "gps_nmea.h"
#include "storage.h"

#include <stdio.h>
#include "esp_log.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"

static const char *TAG = "collar";

static void radio_send(uint8_t fport, const uint8_t *data, size_t len) {
  /* TODO: LoRaWAN Class A uplink on LORAWAN_UPLINK_FPORT */
  ESP_LOGI(TAG, "stub uplink fPort=%u len=%u", (unsigned)fport, (unsigned)len);
  for (size_t i = 0; i < len; i++) {
    printf("%02X", data[i]);
  }
  printf("\n");
  (void)data;
}

static void buzzer_ms(uint32_t on_ms, uint32_t off_ms, uint8_t repeats) {
  /* TODO: GPIO BOARD_BUZZER_GPIO */
  ESP_LOGI(TAG, "buzzer on=%u off=%u x%u", (unsigned)on_ms, (unsigned)off_ms, (unsigned)repeats);
}

static void pulse_ms(uint32_t duration_ms) {
  /* TODO: GPIO BOARD_HV_PULSE_GPIO — welfare review required */
  ESP_LOGW(TAG, "HV pulse stub %u ms", (unsigned)duration_ms);
}

void app_main(void) {
  ESP_LOGI(TAG, "LivestokOS collar-v1 starting (Heltec pins from board.h)");

  gps_nmea_init();
  storage_init();

  deterrent_hw_t hw = {.buzzer_ms = buzzer_ms, .pulse_ms = pulse_ms};
  deterrent_init(&hw);

  collar_ctx_t ctx = {
      .online = false, /* until LoRaWAN join succeeds */
      .battery_pct = 100,
      .accel_xyz_g = NULL,
      .accel_samples = 0,
      .radio_send = radio_send,
  };

  while (1) {
    size_t n = collar_run_cycle(&ctx);
    ESP_LOGI(TAG, "cycle online=%d sent=%u buffered=%u", (int)ctx.online, (unsigned)n,
             (unsigned)storage_count());
    vTaskDelay(pdMS_TO_TICKS(BOARD_UPLINK_INTERVAL_S * 1000));
  }
}
