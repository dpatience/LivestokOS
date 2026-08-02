# GPS collar v1 — reference device

The LivestokOS **reference GPS collar** is the first hardware product. Backend support already exists via the `gps_collar_v1` codec, geofence enforcement, and LoRaWAN downlink commands.

## Purpose

| Capability | Software consumer |
|------------|-------------------|
| GPS position | Paddock map, geofence (`keep_in` polygons) |
| Speed | Movement analysis, twin state |
| Behavior (grazing, ruminating, walking, …) | Grazing coach, daily summaries, consult context |
| Battery % | Fleet health alerts (`LOW_BATTERY` at 15%) |
| Deterrent (buzzer + pulse) | Virtual fence — `return_to_paddock` on breach |

## Block diagram

```
                    ┌─────────────────────────────────────┐
                    │         Heltec ESP32-LoRa           │
                    │  ┌─────────┐  ┌─────────────────┐  │
                    │  │ LoRaWAN │  │  Application    │  │
                    │  │ stack   │◄─┤  • GPS poll     │  │
                    │  │ (Class A)│  │  • ADXL345 read │  │
                    │  └────┬────┘  │  • Behavior ML  │  │
                    │       │       │  • Frame encode │  │
                    │       │       │  • Downlink RX  │  │
                    │  ┌────┴────┐  └────────┬────────┘  │
                    │  │  I2C    │           │           │
                    │  │  UART   │           │ GPIO      │
                    └──┼─────────┼───────────┼───────────┘
                       │         │           │
                  ADXL345    Neo-6M      Buzzer + HV driver
                  (I2C)      (UART)      (deterrent output)
                       │
                  Fuel gauge / ADC
                  (battery SOC)
                       │
                  Li-Po 1000mAh ←── 5V solar + charge IC
```

## Firmware modules (mirror backend apps)

Structure firmware the way the backend splits concerns:

| Module | Backend analogue | Responsibility |
|--------|------------------|----------------|
| `lorawan/` | `livestok_os_ingest` | OTAA join, uplink scheduling, fPort routing |
| `codec/gps_collar_v1/` | `Ingest.Codec.GpsCollarV1` | 14-byte frame encode/decode |
| `sensors/gps/` | — | Neo-6M NMEA parse, fix quality, speed |
| `sensors/accel/` | — | ADXL345 sampling, feature extraction |
| `behavior/` | twin + downsampler | Classify → behavior code + confidence |
| `deterrent/` | `LoRaWAN.Downlink` | fPort 10 handler → buzzer/pulse sequence |
| `power/` | `FleetHealthWorker` | Sleep modes, SOC, solar charge |
| `storage/` | codec flags bit 0 | Ring buffer for offline readings |

## Documents in this folder

- [firmware-readiness.md](firmware-readiness.md) — **can we build firmware yet?** gap analysis
- [bom.md](bom.md) — parts list, validation, alternatives
- [firmware-contract.md](firmware-contract.md) — uplink/downlink byte layouts (must match backend)
- [test-vectors.md](test-vectors.md) — hex frames for encoder unit tests
- [pinout.md](pinout.md) — GPIO / bus wiring (Heltec V3)
- [behavior-classifier-v1.md](behavior-classifier-v1.md) — on-collar behavior rules
- [chirpstack-profile.md](chirpstack-profile.md) — LoRaWAN provisioning
- [power-budget.md](power-budget.md) — energy budget for battery + solar

## Acceptance criteria (collar v1 done)

- [ ] OTAA join to farm ChirpStack; DevEUI visible in network server
- [ ] Uplink decodes correctly via backend `GpsCollarV1` codec test
- [ ] Device paired in app with `codec: gps_collar_v1`, bound to test cow
- [ ] Position appears on paddock map within one uplink cycle
- [ ] Geofence breach triggers downlink; collar actuates deterrent within Class A window
- [ ] 12+ hours offline buffer replays with `stored_reading` flag set
- [ ] Battery reported; low-battery alert fires below 15%
- [ ] Enclosure survives field mounting (IP rating TBD)
