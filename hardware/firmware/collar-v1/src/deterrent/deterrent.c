#include "deterrent.h"

static deterrent_hw_t s_hw;
static int s_ready;

void deterrent_init(const deterrent_hw_t *hw) {
  if (!hw) {
    s_ready = 0;
    return;
  }
  s_hw = *hw;
  s_ready = 1;
}

static void do_return_to_paddock(void) {
  /* Suggested sequence from pinout.md — tune after welfare review */
  if (s_hw.buzzer_ms) {
    s_hw.buzzer_ms(500, 200, 3);
  }
  if (s_hw.pulse_ms) {
    s_hw.pulse_ms(100);
  }
}

static void do_audio(void) {
  if (s_hw.buzzer_ms) {
    s_hw.buzzer_ms(400, 150, 4);
  }
}

static void do_pulse(void) {
  if (s_hw.pulse_ms) {
    s_hw.pulse_ms(100);
  }
}

int deterrent_handle_downlink(uint8_t fport, const uint8_t *data, uint8_t len) {
  if (!s_ready || fport != LORAWAN_DOWNLINK_FPORT || !data || len < 1) {
    return -1;
  }

  uint8_t cmd = data[0];
  switch (cmd) {
    case DL_NOOP:
      return DL_NOOP;
    case DL_RETURN_TO_PADDOCK:
      do_return_to_paddock();
      return DL_RETURN_TO_PADDOCK;
    case DL_AUDIO_WARNING:
      do_audio();
      return DL_AUDIO_WARNING;
    case DL_PULSE:
      do_pulse();
      return DL_PULSE;
    default:
      return -1;
  }
}
