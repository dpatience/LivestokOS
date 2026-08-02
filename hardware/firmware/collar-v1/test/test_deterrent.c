#include "deterrent.h"

#include <stdio.h>

static int g_fail;
static int g_buzz;
static int g_pulse;

static void buzz(uint32_t on_ms, uint32_t off_ms, uint8_t repeats) {
  (void)on_ms;
  (void)off_ms;
  (void)repeats;
  g_buzz++;
}

static void pulse(uint32_t ms) {
  (void)ms;
  g_pulse++;
}

static void expect_eq(const char *name, int got, int exp) {
  if (got != exp) {
    fprintf(stderr, "FAIL %s got=%d exp=%d\n", name, got, exp);
    g_fail++;
  } else {
    printf("PASS %s\n", name);
  }
}

void test_deterrent(void) {
  g_buzz = g_pulse = 0;
  deterrent_hw_t hw = {.buzzer_ms = buzz, .pulse_ms = pulse};
  deterrent_init(&hw);

  uint8_t cmd;
  cmd = 0x00;
  expect_eq("noop", deterrent_handle_downlink(10, &cmd, 1), DL_NOOP);
  expect_eq("noop_no_hw", g_buzz + g_pulse, 0);

  cmd = 0x01;
  expect_eq("return", deterrent_handle_downlink(10, &cmd, 1), DL_RETURN_TO_PADDOCK);
  expect_eq("return_buzz", g_buzz, 1);
  expect_eq("return_pulse", g_pulse, 1);

  cmd = 0x02;
  expect_eq("audio", deterrent_handle_downlink(10, &cmd, 1), DL_AUDIO_WARNING);

  cmd = 0x03;
  expect_eq("pulse", deterrent_handle_downlink(10, &cmd, 1), DL_PULSE);

  cmd = 0x01;
  expect_eq("wrong_port", deterrent_handle_downlink(1, &cmd, 1), -1);
}

int test_deterrent_failures(void) {
  return g_fail;
}
