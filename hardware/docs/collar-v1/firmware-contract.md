# Firmware contract — gps_collar_v1

This document is the **hardware-side mirror** of the backend codec. Byte layouts must match exactly or ingest will reject or misdecode frames.

**Backend source of truth:**
- `backend/apps/livestok_os_ingest/lib/livestok_os/ingest/codec/gps_collar_v1.ex`
- `backend/apps/livestok_os_ingest/lib/livestok_os/lorawan/downlink.ex`

---

## LoRaWAN parameters

| Parameter | Value |
|-----------|-------|
| Uplink application payload | `gps_collar_v1` binary (see below) |
| Uplink fPort | **1** (recommended — document in ChirpStack device profile; backend decodes by device `codec`, not fPort) |
| Downlink fPort | **10** (mandatory — matches backend) |
| Device class | **A** (downlink in RX1/RX2 after uplink) |
| Device identity | DevEUI → `devices.serial` |
| Join | OTAA via ChirpStack |

---

## Uplink: `gps_collar_v1` frame (14 bytes, big-endian)

One reading per frame. Multiple frames may be concatenated in a single uplink when flushing offline buffer.

```
Offset  Size  Field                  Encoding
------  ----  -----                  ----------
0       4     latitude               int32, degrees × 1e5
4       4     longitude              int32, degrees × 1e5
8       2     speed                  uint16, centimetres per second
10      1     battery                uint8, 0–100 (percent)
11      1     behavior               uint8, code (see table)
12      1     behavior_confidence    uint8, 0–100 (percent)
13      1     flags                  uint8, bit 0 = stored/offline reading
```

### Encoding examples (firmware pseudocode)

```c
// latitude/longitude: -90..90 / -180..180
int32_t lat_encoded = (int32_t)(latitude * 100000.0);
int32_t lng_encoded = (int32_t)(longitude * 100000.0);

// speed: m/s → cm/s
uint16_t speed_encoded = (uint16_t)(speed_mps * 100.0);

// flags
uint8_t flags = stored_offline ? 0x01 : 0x00;
```

### Behavior codes

| Code | String (backend) |
|------|------------------|
| 0 | unknown |
| 1 | grazing |
| 2 | ruminating |
| 3 | walking |
| 4 | resting |
| 5 | idle |
| 6 | running |

### Offline / store-and-forward

When gateway coverage is lost:

1. Continue GPS + behavior sampling on schedule (or event-triggered)
2. Store encoded 14-byte frames in flash ring buffer
3. On reconnect, concatenate N frames into one uplink
4. Set **flags bit 0** on every frame that was buffered (not live)

Backend sets `data.stored_reading: true` on decoded reading.

### Timestamp gap

The v1 frame carries **no sample timestamp**. Implications:

| Path | Timestamp used |
|------|----------------|
| Raw `data` → `gps_collar_v1` decode | **`DateTime.utc_now()`** at ingest (see `gateway.ex` `parse_timestamp(nil)`) |
| ChirpStack `object` JSON with `timestamp` field | Value from JSON / event time |
| JSON codec with ISO8601 per reading | Per-reading timestamp |

**Firmware impact:** Buffered readings flushed in one uplink all appear at **receive time** on the map and in geofence history — only the `stored_reading` flag distinguishes them.

**Workarounds for v1:**

1. **Accept** — live position correct; historical grazing timeline approximate
2. **JSON uplink** — pre-decode in firmware or edge gateway with `"timestamp":"2026-08-02T14:30:00Z"` per reading (`codec: json`)
3. **Propose v2 codec** — add uint32 Unix time (requires backend codec extension)

Product docs mention "accurate timestamps upon reconnection" — that requires option 2 or 3; binary v1 alone does not satisfy it.

---

## Downlink: fPort 10 command frame

Minimum frame: **1 byte** command code. Bytes 1+ reserved for future payload.

| Command | Code | Firmware action (suggested) |
|---------|------|----------------------------|
| noop | 0x00 | Ignore |
| return_to_paddock | 0x01 | Full deterrent sequence (buzzer → pulse per policy) |
| audio_warning | 0x02 | Buzzer pattern only |
| pulse | 0x03 | HV pulse only |

Backend encoder (`encode_frame/2`) currently sends only the command byte.

### Receive timing (Class A)

1. Collar completes uplink
2. Opens RX1 (~1 s after uplink) and RX2 (~2 s) windows
3. ChirpStack must queue downlink before window closes
4. Firmware: parse fPort == 10, read byte 0, dispatch to deterrent module

Geofence breaches create `DeterrentCommand` with `command_type: "return_to_paddock"`. Dispatcher runs every ~15s — collar should uplink frequently enough to receive downlinks promptly.

Commands expire after **6 hours** if not delivered.

---

## Gateway ingest (what the collar indirectly sends)

The collar sends raw LoRa RF. The **gateway** posts to LivestokOS:

```json
{
  "gateway_eui": "GW-REGISTERED-EUI",
  "dev_eui": "A840411D4186E0D0",
  "data": "<base64 of application payload>"
}
```

Collar firmware does not implement HTTP — but DevEUI in firmware must match `dev_eui` in this payload.

---

## Device identity (serial / NFC / QR)

| Identity | Role |
|----------|------|
| **DevEUI** | Canonical id — firmware reads from LoRa module; becomes `devices.serial` |
| **NFC** | Alias for pairing — NDEF should carry **same DevEUI** (or pair URL), not only tag UID |
| **QR** | Alias for pairing — encode same DevEUI / pair URL |

Firmware must not invent a random serial. Full trust model: [device-identity-and-trust.md](../device-identity-and-trust.md).

## Device registration (farmer / support)

When pairing in the app:

```json
{
  "serial": "<DevEUI hex>",
  "hardware_type": "gps_collar",
  "codec": "gps_collar_v1"
}
```

**Critical:** Auto-provisioned devices default to `codec: json`. Collars using binary frames **must** have `gps_collar_v1` set at pair time or via admin.

**Critical:** Do not pair with NFC **tag UID** unless manufacturing programmed that UID to equal DevEUI — otherwise uplinks create a different device.

---

## Test vectors

Run backend codec tests to validate firmware output:

```bash
cd backend && mix test apps/livestok_os_ingest/test/livestok_os/ingest/codec_test.exs
```

Add firmware unit tests that assert byte-exact frames for known lat/lng/speed/battery/behavior inputs.

Example decode (from backend):

- lat = -0.78930 → int32 `-78930` → bytes `FF FE CB AE` (big-endian signed)
- lng = 36.43160 → int32 `3643160` → bytes `00 37 97 18`
- Verify with your encoder against `GpsCollarV1.decode/2`

---

## What firmware must NOT do

- Send NMEA strings as application payload (unless using a gateway-side decoder — not in reference design)
- Rely on HTTP deterrent polling (requires JWT — not available to collar)
- Expect backend to classify raw accelerometer (must send behavior code)
- Use a different fPort for downlink than **10**
