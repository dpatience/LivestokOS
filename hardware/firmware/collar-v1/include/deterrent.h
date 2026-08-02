/**
 * Virtual-fence deterrent — LoRaWAN fPort 10 downlink handler.
 * Matches backend LivestokOs.LoRaWAN.Downlink command codes.
 */
#ifndef LIVESTOK_DETERRENT_H
#define LIVESTOK_DETERRENT_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define LORAWAN_DOWNLINK_FPORT 10
#define LORAWAN_UPLINK_FPORT 1

typedef enum {
  DL_NOOP = 0x00,
  DL_RETURN_TO_PADDOCK = 0x01,
  DL_AUDIO_WARNING = 0x02,
  DL_PULSE = 0x03
} downlink_cmd_t;

/** Platform hooks — implemented per board / host stub. */
typedef struct {
  void (*buzzer_ms)(uint32_t on_ms, uint32_t off_ms, uint8_t repeats);
  void (*pulse_ms)(uint32_t duration_ms);
} deterrent_hw_t;

void deterrent_init(const deterrent_hw_t *hw);

/**
 * Handle fPort 10 payload. Returns command code acted on, or -1 if ignored.
 */
int deterrent_handle_downlink(uint8_t fport, const uint8_t *data, uint8_t len);

#ifdef __cplusplus
}
#endif

#endif /* LIVESTOK_DETERRENT_H */
