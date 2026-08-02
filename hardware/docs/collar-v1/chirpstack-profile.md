# ChirpStack device profile — GPS collar v1

LoRaWAN parameters for provisioning collars in ChirpStack v4. Backend does not enforce these — they must match firmware and gateway.

---

## Region

Set once per farm deployment:

| Region | Band | Typical use |
|--------|------|-------------|
| EU868 | Europe, Kenya, much of Africa | Default if unsure — confirm local regulations |
| US915 | Americas | Sub-band must match gateway |
| AU915 | Australia | |

Heltec board, gateway HAT, and ChirpStack region **must match**.

---

## Device profile (ChirpStack)

| Field | Value |
|-------|-------|
| Name | `livestokos-gps-collar-v1` |
| MAC version | 1.0.3 or 1.1 (match firmware stack) |
| Regional parameters | RP002-1.0.3 (or regional equivalent) |
| Supports OTAA | yes |
| Device class | **A** |
| RX1 delay | 1 s (default) |
| RX2 DR | region default |

### Codec on network server

**None** — decode on LivestokOS backend via `gps_collar_v1`. ChirpStack should forward **raw base64** `data` in uplink events, not run a device codec that strips binary.

If ChirpStack `object` JSON is populated, backend uses it as pre-decoded reading (bypasses binary codec). For reference collar, leave LNS codec empty.

---

## Application

| Field | Value |
|-------|-------|
| Name | `LivestokOS Collars` |
| Description | Farm herd GPS collars |

---

## Device (per collar)

| Field | Source |
|-------|--------|
| DevEUI | Heltec label / `WiFi.MAC` derived / module OTP |
| Join EUI (AppEUI) | From ChirpStack application |
| AppKey | Generated at provision — store in firmware NVS |
| Name | `collar-<tag_id>` or DevEUI |

**LivestokOS pairing:** `devices.serial` = DevEUI (hex string, case as received from ChirpStack — backend matches string).

---

## Ports

| Direction | fPort | Payload |
|-----------|-------|---------|
| Uplink | **1** | `gps_collar_v1` binary (14 × N bytes) |
| Downlink | **10** | 1-byte command (see firmware-contract.md) |

Backend downlink module hardcodes fPort 10.

---

## Airtime and payload limits

Concatenated offline frames must fit in one LoRaWAN packet.

| SF | Max application payload (approx, EU868) |
|----|----------------------------------------|
| SF7 | 222 bytes → **15 frames** (210 bytes) |
| SF8 | 222 bytes |
| SF9 | 115 bytes → **8 frames** (112 bytes) |
| SF10 | 51 bytes → **3 frames** (42 bytes) |
| SF11 | 51 bytes |
| SF12 | 51 bytes |

**Firmware rule:** Cap flush batch by current SF or use fixed max **3 frames (42 bytes)** for safety until ADR stable.

Recommended initial settings:

- **ADR enabled** after join
- Start **SF7**, BW 125 kHz, CR 4/5
- Uplink interval 15 min (adjust in firmware)

---

## OTAA join flow (firmware)

```
1. Power on → read DevEUI, JoinEUI, AppKey from NVS
2. LMIC/RadioLib join network
3. On EV_JOINED → save session keys to NVS
4. Schedule first uplink
5. On join fail × N → backoff, retry every 30 min
```

---

## LivestokOS integration checklist

1. Gateway registered in ChirpStack with correct `gatewayId`
2. `lora_gateways` row in LivestokOS with same EUI + token
3. `CHIRPSTACK_MQTT_HOST` or HTTP webhook to `/api/lorawan/ingest`
4. Device paired: `codec: gps_collar_v1`, bound to cow
5. For downlink: `CHIRPSTACK_API_URL` + `CHIRPSTACK_API_TOKEN`
6. **Known issue:** downlink dispatcher filters `hardware_type == "lora_collar"` only — use auto-provision type or patch backend for `gps_collar`

---

## Environment variables (backend)

From `backend/.env.example`:

```
CHIRPSTACK_MQTT_HOST=chirpstack.example.local
CHIRPSTACK_MQTT_PORT=1883
CHIRPSTACK_API_URL=http://chirpstack.example.local:8090
CHIRPSTACK_API_TOKEN=<api-token>
```

Downlink disabled if API URL/token missing — geofence alerts still fire but collar won't receive RF commands.
