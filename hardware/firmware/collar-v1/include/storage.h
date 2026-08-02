/**
 * Offline store-and-forward ring buffer for gps_collar_v1 frames.
 */
#ifndef LIVESTOK_STORAGE_H
#define LIVESTOK_STORAGE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "gps_collar_v1.h"

#ifdef __cplusplus
extern "C" {
#endif

#ifndef STORAGE_CAPACITY
#define STORAGE_CAPACITY 48 /**< max buffered frames (~11 hours @ 15 min) */
#endif

void storage_init(void);

/** Push one encoded frame. Overwrites oldest if full. */
bool storage_push(const uint8_t frame[GPS_COLLAR_V1_FRAME_SIZE]);

/** Number of frames waiting. */
size_t storage_count(void);

/**
 * Pop up to max_frames into out (concatenated). Returns frames popped.
 * Cleared from buffer.
 */
size_t storage_pop_concat(uint8_t *out, size_t max_bytes, size_t *bytes_written);

#ifdef __cplusplus
}
#endif

#endif /* LIVESTOK_STORAGE_H */
