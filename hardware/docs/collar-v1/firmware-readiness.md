# Firmware readiness assessment

Honest evaluation of whether current hardware docs are enough to **implement and ship** collar firmware for LivestokOS.

**Verdict: ~60% ready.** Protocol and system integration are well covered; implementation details needed to write code are still missing or underspecified.

---

## Ready to build (sufficient)

| Area | Where documented | Notes |
|------|------------------|-------|
| Uplink byte layout | [firmware-contract.md](firmware-contract.md) | 14-byte `gps_collar_v1`, big-endian — matches backend codec |
| Downlink command codes | [firmware-contract.md](firmware-contract.md) | fPort 10, bytes 0x00–0x03 |
| Behavior enum | [firmware-contract.md](firmware-contract.md) | Codes 0–6 match `GpsCollarV1` module |
| Offline flag semantics | [firmware-contract.md](firmware-contract.md) | Bit 0 → `stored_reading` |
| Multi-frame uplink | [firmware-contract.md](firmware-contract.md) | Concatenate 14-byte frames |
| DevEUI identity | [README.md](README.md), product docs | `serial` = DevEUI |
| Codec at pair time | [firmware-contract.md](firmware-contract.md) | Must set `gps_collar_v1` |
| Fleet health thresholds | [power-budget.md](power-budget.md) | 12h offline, 15% battery |
| System flow | [system-overview.md](../system-overview.md) | Gateway → ChirpStack → ingest → geofence → downlink |
| Test vectors | [test-vectors.md](test-vectors.md) | Hex frames validated against backend tests |
| ChirpStack OTAA profile | [chirpstack-profile.md](chirpstack-profile.md) | Region, join, ports |
| Proposed pin map | [pinout.md](pinout.md) | Heltec V3 + Neo-6M + ADXL345 |
| Behavior classifier v0 | [behavior-classifier-v1.md](behavior-classifier-v1.md) | Rule-based first implementation |

---

## Gaps that block or risk firmware (must resolve)

### 1. No timestamp in `gps_collar_v1` frame — **HIGH**

The 14-byte codec has **no sample timestamp**. When ChirpStack delivers raw `data`, the backend sets `timestamp` to **receive time** (`DateTime.utc_now()`), not when the GPS fix was taken.

**Impact:** Offline store-and-forward marks `stored_reading: true` but **all buffered readings appear at flush time** on the map and geofence history. Retrospective grazing analysis is wrong.

**Options for firmware v1:**

| Option | Tradeoff |
|--------|----------|
| A. Accept limitation for v1 | Simplest; map shows "last known" correctly, history wrong |
| B. Uplink JSON via `codec: json` with ISO8601 `timestamp` per reading | Larger payloads; bypasses binary codec |
| C. Propose `gps_collar_v2` with uint32 Unix time in frame | Requires backend codec change |

See [firmware-contract.md — Timestamp gap](firmware-contract.md#timestamp-gap).

### 2. Behavior classifier was unspecified — **HIGH** (now draft in behavior-classifier-v1.md)

Backend expects pre-classified `behavior` + `confidence` bytes. No ML model, thresholds, or sampling rate existed until the draft spec. Firmware cannot compile without this.

### 3. Pin map and wiring — **HIGH** (now draft in pinout.md)

BOM lists parts but not GPIO, I2C addresses, UART baud, or deterrent driver pins. Draft pinout must be verified on actual Heltec board revision.

### 4. LoRaWAN stack parameters — **MEDIUM** (now in chirpstack-profile.md)

Region, SF, payload limits, OTAA keys flow, and max concatenated frame size were not fixed. Wrong region or SF → no join or truncated payloads.

### 5. Downlink device selection backend bug — **MEDIUM**

`DownlinkDispatcher` only selects devices with `hardware_type == "lora_collar"`, **not** `"gps_collar"` (what farmers select when pairing).

**Workaround until backend fix:** pair with `lora_collar` or auto-provision path; or patch `downlink_dispatcher.ex` to include `gps_collar`.

### 6. Deterrent hardware spec — **MEDIUM**

Piezo + HV pulse mentioned but no schematic, timing, max duration, or safety interlock. Firmware can stub GPIO toggles; field use needs electrical design.

### 7. Firmware framework not chosen — **MEDIUM**

No decision: ESP-IDF + LoRaWAN stack vs Arduino + RadioLib vs Heltec LoRaWAN library. Affects project structure under `hardware/firmware/`.

### 8. No reference firmware skeleton — **MEDIUM**

`hardware/firmware/` is empty. Next step is scaffold with frame encoder + unit tests.

### 9. Downlink ack — **LOW**

Backend marks command `sent` when queued to ChirpStack, not when collar actuates. No collar→server ack required for v1. Optional future: confirmed downlink + ack byte in uplink.

### 10. Agent deterrent command names — **LOW**

Livestock AI may issue `sound` / `vibration`; downlink expects `audio_warning` / `pulse`. Collar only sees downlink bytes — no firmware action needed unless agent path is used.

---

## Minimum additions before coding

1. ✅ Test vectors (hex) — [test-vectors.md](test-vectors.md)
2. ✅ Pin map draft — [pinout.md](pinout.md)
3. ✅ Behavior classifier v0 — [behavior-classifier-v1.md](behavior-classifier-v1.md)
4. ✅ ChirpStack profile — [chirpstack-profile.md](chirpstack-profile.md)
5. ✅ Choose framework — **C + ESP-IDF** (host gcc tests first)
6. ✅ Scaffold `hardware/firmware/collar-v1/` — `make test` green
7. ⬜ Resolve timestamp strategy (pick A, B, or C above) — v1 accepts A for now
8. ⬜ Fix or document `gps_collar` downlink dispatcher mismatch

---

## What you can start today

With the added docs, you can immediately implement:

- `gps_collar_v1` frame encoder/decoder (C) with [test-vectors.md](test-vectors.md)
- GPS NMEA → lat/lng/speed pipeline
- ADXL345 driver + [behavior-classifier-v1.md](behavior-classifier-v1.md) rules
- LoRaWAN join + uplink on fPort 1 using [chirpstack-profile.md](chirpstack-profile.md)
- Downlink handler on fPort 10

Defer until later: HV pulse PCB, production enclosure, OTA, `gps_collar_v2` timestamps.
