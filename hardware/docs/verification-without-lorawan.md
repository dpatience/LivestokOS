# How we know the firmware works (without LoRaWAN)

LoRaWAN is the **radio transport**. Most of LivestokOS collar logic can be proven before any radio exists. Treat verification as a ladder — climb it in order.

```
5  Field: Heltec + GPS + accel (still no LoRa) → USB serial log of frames
4  Backend: HTTP telemetry ingest → map / geofence / twin
3  Contract: C encode == Elixir decode (make test + mix codec_test)
2  Logic: make sim (duty cycle, buffer, deterrent)
1  Unit: make test (codec, NMEA, behavior, storage)

Today: levels 1–3 runnable; level 4 with farm JWT; level 5 needs board.
```

## Level 1 — Unit tests (no hardware)

```bash
cd hardware/firmware/collar-v1
make test
```

Proves:

- `gps_collar_v1` bytes match backend test vectors
- NMEA → lat/lng/speed
- Behavior classifier emits valid codes 0–6
- Offline ring buffer flush is multiples of 14 bytes
- Downlink command codes map to buzzer/pulse hooks

**If this fails, the collar cannot talk to LivestokOS correctly — fix before buying parts.**

## Level 2 — Host simulator

```bash
make sim
```

Proves the duty-cycle story: online uplink → offline store → reconnect flush → `return_to_paddock` deterrent sequence (GPIO stubbed).

## Level 3 — Same bytes as the Elixir codec

```bash
cd hardware/firmware/collar-v1 && make test
cd backend && mix test apps/livestok_os_ingest/test/livestok_os/ingest/codec_test.exs
```

Both must stay green. Vectors live in `docs/collar-v1/test-vectors.md`.

Decode any hex frame on the host:

```bash
make decode HEX=FFFECBAE00379718002A57015C01
```

## Level 4 — Prove against the running backend (no LoRa)

Firmware emits a **JSON reading**. Post it with JWT — same post-ingest hooks as LoRaWAN (geofence, twin, map).

```bash
cd hardware/firmware/collar-v1
make dump SERIAL=YOUR-DEVICE-SERIAL
# writes build/sample_ingest.json
```

```bash
curl -sS -X POST "$API/api/telemetry/ingest" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d @build/sample_ingest.json
```

Check:

1. Device `last_seen_at` updates  
2. Cow appears on paddock map  
3. Behavior label in twin / API  
4. Exit a keep-in paddock → `GEOFENCE_BREACH` alert  

Deterrent **RF** needs LoRa later; here you prove sensing + codec + ingest + geofence detection.

## Level 5 — Bench with Heltec, still no LoRa

Flash ESP-IDF stub, wire Neo-6M + ADXL345, log hex frames over USB. Decode with `make decode HEX=...`.

You prove sensors and power; radio stays future work.

## What “works” means

| Claim | How you know |
|-------|----------------|
| Wire format correct | `make test` + Elixir codec test |
| Offline buffer correct | `make sim` flush of 42-byte concat |
| Deterrent command map correct | unit test on fPort 10 bytes |
| Farm software accepts collar data | HTTP ingest → map/alerts |
| Sensors produce real fixes | Heltec serial log outdoors |
| Full virtual fence RF loop | Needs LoRaWAN later |

**Bottom line:** Without LoRaWAN you can fully prove the collar is LivestokOS-compatible. You cannot yet prove RF coverage or Class A downlink — that is a later gate, not a blocker for firmware or mechanical work.
