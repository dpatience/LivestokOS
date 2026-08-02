# Hardware roadmap

Sequenced to follow backend maturity in `backend/ENGINEERING_PLAN.md` Phase 1 (chip & device integration).

## Phase 0 — Dev kit (current)

**Goal:** Prove software contract on bench.

| Deliverable | Software dependency |
|-------------|---------------------|
| 1× Heltec ESP32-LoRa collar breadboard | `gps_collar_v1` codec |
| 1× gateway (Pi + SX1302 or Heltec relay) | `lora_gateways` + ChirpStack |
| OTAA join + uplink decode test | `LoRaWAN.Gateway` |
| Pair + bind in farmer app | `POST /api/devices` |
| Map position visible | WebSocket / poll API |

**Exit criteria:** End-to-end uplink from collar to paddock map with correct behavior byte and battery.

## Phase 1 — Virtual fence (collar v1 alpha)

**Goal:** Close the geofence loop with downlink deterrent.

| Deliverable | Software dependency |
|-------------|---------------------|
| fPort 10 downlink handler | `LoRaWAN.Downlink` |
| Piezo + HV pulse actuation | `return_to_paddock` command |
| Geofence breach test | `GeofenceEnforcer` |
| Store-and-forward buffer | flags bit 0 in codec |
| 3D-printed enclosure v1 | — |

**Exit criteria:** Cow (or human with collar) exits paddock polygon → alert in app → collar deterrent within 1–2 uplink cycles.

## Phase 2 — Field hardening (collar v1 beta)

**Goal:** Multi-day pasture deployment.

| Deliverable | Notes |
|-------------|-------|
| Power measurement + tuned duty cycle | See power-budget.md |
| Fuel gauge for accurate SOC | Fleet health alerts |
| M8/M10 GPS upgrade evaluation | Fix time + accuracy |
| PETG/ASA enclosure, IP54 | UV, rain |
| OTA firmware update (optional) | ESP32 OTA via WiFi bench or UART field |

**Exit criteria:** 7-day field trial; `< 15%` battery alert validated; no false geofence breaches from GPS drift.

## Phase 3 — Gateway productization

**Goal:** Farmer-installable edge stack.

| Deliverable | Software dependency |
|-------------|---------------------|
| K3s / Docker ChirpStack on Pi | `deploy/k3s/` (engineering plan) |
| Gateway provisioning runbook | Admin docs |
| LTE backhaul option | Remote farms |

## Phase 4 — Device family expansion

Aligned with backend codecs already defined.

### Rumen bolus v1

| Aspect | Detail |
|--------|--------|
| Codec | `rumen_bolus_v1` — 6 bytes: temp, pH, battery |
| Sensors | Temperature, rumen pH probe |
| Radio | LoRaWAN (no GPS) |
| Enclosure | Swallowable / retrievable form factor (regulatory) |

### Ear tag

| Aspect | Detail |
|--------|--------|
| Identity | NFC UID → `serial` or `iso_tag` |
| Telemetry | Optional lightweight uplink; often scan-driven |
| Codec | `json` or future ear_tag_v1 |

### Future collar v2

- Multi-band GNSS, dead reckoning
- On-device geofence (offline breach without downlink latency)
- Larger payload for raw accel windows (optional Cayenne LPP mode)

## Parallel software work that unblocks hardware

| Backend item | Hardware impact |
|--------------|-----------------|
| ChirpStack MQTT fully wired | Gateway ingest reliability |
| Downlink dispatcher in production | Virtual fence depends on it |
| Device profile sets codec at provision | Avoid `json` default mismatch |
| Agent deterrent command mapping | `sound`/`vibration` → `audio_warning`/`pulse` |

## Repository structure (future)

```
hardware/
├── docs/           ← planning (this phase)
├── firmware/
│   ├── collar-v1/  ESP-IDF or Arduino project
│   ├── shared/     codec, lorawan helpers
│   └── gateway/    (optional) bridge config
├── mechanical/
│   └── collar-v1/  STL, OpenSCAD
└── tools/
    └── frame_encoder/  test vector generator matching backend tests
```

Mirror backend umbrella layout: shared contracts in one place, device-specific apps underneath.
