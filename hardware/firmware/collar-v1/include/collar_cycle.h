#ifndef LIVESTOK_COLLAR_CYCLE_H
#define LIVESTOK_COLLAR_CYCLE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
  bool online;
  uint8_t battery_pct;
  const float *accel_xyz_g;
  uint16_t accel_samples;
  void (*radio_send)(uint8_t fport, const uint8_t *data, size_t len);
} collar_ctx_t;

size_t collar_run_cycle(const collar_ctx_t *ctx);

#ifdef __cplusplus
}
#endif

#endif
