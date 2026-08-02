#include "storage.h"

#include <string.h>

static uint8_t s_buf[STORAGE_CAPACITY][GPS_COLLAR_V1_FRAME_SIZE];
static size_t s_head;
static size_t s_tail;
static size_t s_count;

void storage_init(void) {
  s_head = s_tail = s_count = 0;
}

bool storage_push(const uint8_t frame[GPS_COLLAR_V1_FRAME_SIZE]) {
  if (!frame) {
    return false;
  }
  if (s_count == STORAGE_CAPACITY) {
    /* drop oldest */
    s_tail = (s_tail + 1) % STORAGE_CAPACITY;
    s_count--;
  }
  memcpy(s_buf[s_head], frame, GPS_COLLAR_V1_FRAME_SIZE);
  s_head = (s_head + 1) % STORAGE_CAPACITY;
  s_count++;
  return true;
}

size_t storage_count(void) {
  return s_count;
}

size_t storage_pop_concat(uint8_t *out, size_t max_bytes, size_t *bytes_written) {
  if (!out || max_bytes < GPS_COLLAR_V1_FRAME_SIZE) {
    if (bytes_written) {
      *bytes_written = 0;
    }
    return 0;
  }

  size_t max_frames = max_bytes / GPS_COLLAR_V1_FRAME_SIZE;
  size_t n = s_count < max_frames ? s_count : max_frames;
  size_t written = 0;

  for (size_t i = 0; i < n; i++) {
    memcpy(&out[written], s_buf[s_tail], GPS_COLLAR_V1_FRAME_SIZE);
    written += GPS_COLLAR_V1_FRAME_SIZE;
    s_tail = (s_tail + 1) % STORAGE_CAPACITY;
    s_count--;
  }

  if (bytes_written) {
    *bytes_written = written;
  }
  return n;
}
