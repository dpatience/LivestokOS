# Test vectors — gps_collar_v1

Byte-exact frames for firmware encoder validation. Each vector was derived from `backend/apps/livestok_os_ingest/test/livestok_os/ingest/codec_test.exs` and must decode identically via:

```bash
cd backend && mix test apps/livestok_os_ingest/test/livestok_os/ingest/codec_test.exs
```

All multi-byte integers are **big-endian**.

---

## Vector 1 — Single frame (grazing, stored flag set)

**Decoded values:**

| Field | Value |
|-------|-------|
| latitude | -0.78930° |
| longitude | 36.43160° |
| speed | 0.42 m/s (42 cm/s) |
| battery | 87% |
| behavior | 1 (grazing) |
| confidence | 92% |
| flags | 0x01 (stored/offline) |

**Raw hex (14 bytes):**

```
FF FE CB AE 00 37 97 18 00 2A 57 01 5C 01
```

**Base64 (for LoRaWAN ingest simulation):**

```
//7LrgA3lxgAKlcBXAE=
```

**C struct check:**

```c
// lat = -78930, lng = 3643160, speed = 42, batt = 87, beh = 1, conf = 92, flags = 1
uint8_t frame[14] = {
  0xFF, 0xFE, 0xCB, 0xAE, 0x00, 0x37, 0x97, 0x18,
  0x00, 0x2A, 0x57, 0x01, 0x5C, 0x01
};
```

---

## Vector 2 — Resting, live reading (no stored flag)

**Decoded values:**

| Field | Value |
|-------|-------|
| latitude | 1.0° |
| longitude | 2.0° |
| speed | 0 m/s |
| battery | 50% |
| behavior | 4 (resting) |
| confidence | 80% |
| flags | 0x00 |

**Raw hex (14 bytes):**

```
00 01 86 A0 00 03 0D 40 00 00 32 04 50 00
```

---

## Vector 3 — Triple concatenated flush (offline buffer)

Three identical resting frames back-to-back (42 bytes total).

**Single frame hex:** same as Vector 2

**Concatenated hex (42 bytes):**

```
00 01 86 A0 00 03 0D 40 00 00 32 04 50 00
00 01 86 A0 00 03 0D 40 00 00 32 04 50 00
00 01 86 A0 00 03 0D 40 00 00 32 04 50 00
```

Backend must return `{:ok, readings}` with `length(readings) == 3`.

---

## Vector 4 — Invalid length (must reject)

**Raw hex:** `01 02 03` (3 bytes)

Backend: `{:error, {:invalid_frame_length, 3}}`

Firmware encoder should never emit non-multiple-of-14 payloads.

---

## Downlink vectors (fPort 10)

| Command | Hex | Base64 |
|---------|-----|--------|
| noop | `00` | `AA==` |
| return_to_paddock | `01` | `AQ==` |
| audio_warning | `02` | `Ag==` |
| pulse | `03` | `Aw==` |

---

## Encoder golden tests (implement in firmware)

```c
void test_encode_vector1(void) {
  gps_collar_frame_t f = {
    .lat = -0.78930, .lng = 36.43160,
    .speed_mps = 0.42, .battery_pct = 87,
    .behavior = BEHAVIOR_GRAZING, .confidence = 92,
    .stored = true
  };
  uint8_t out[14];
  encode_gps_collar_v1(&f, out);
  assert_memeq(out, expected_v1, 14);
}
```

Run the same bytes through the Elixir decoder in CI (optional cross-language check via a small Mix task or external script).

---

## Edge cases to test

| Case | Input | Expected |
|------|-------|----------|
| Equator/prime meridian | lat=0, lng=0 | all zero coords, valid frame |
| Max speed uint16 | 655.35 m/s | speed field 0xFFFF |
| Unknown behavior | code 99 | Backend label `"unknown"` |
| Battery 0 and 100 | 0, 100 | Pass through as 0%, 100% |
| Negative coords | Sydney-ish lat/lng | Correct signed int32 BE |
