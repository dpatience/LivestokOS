# Farm LoRa gateway

The gateway is **infrastructure**, not a cow-worn device. It pairs with the backend's `lora_gateways` table — not the farmer app's "Pair gateway" inventory row alone.

## Role

```
Collars (LoRaWAN) ──RF──► Gateway ──IP──► ChirpStack ──► LivestokOS ingest
                              ▲
                              └── downlink relay
```

Without a registered gateway, collar uplinks never reach `POST /api/lorawan/ingest`.

## Software alignment

| Backend | Gateway hardware |
|---------|------------------|
| `lora_gateways.gateway_eui` | LoRa concentrator EUI (from SX130x / module) |
| Bearer token auth on ingest | Gateway configured with token in HTTP webhook or MQTT bridge |
| ChirpStack MQTT | `application/+/device/+/event/up` → ingest pipeline |
| Downlink via ChirpStack API | Gateway must support RX for collar Class A windows |

**Env vars** (see `backend/.env.example`):
- `CHIRPSTACK_MQTT_HOST`
- `CHIRPSTACK_API_URL`
- `CHIRPSTACK_API_TOKEN`

## Recommended architectures

### Option A — Heltec / ESP32 single-channel (dev / small herd)

- Same vendor as collar — good for hackathon and ≤20 collars
- Limited capacity; not ideal for production herd scale
- Run ChirpStack Gateway Bridge + minimal LNS on Raspberry Pi nearby

### Option B — Raspberry Pi + SX1302 HAT (recommended farm default)

- Waveshare SX1302 LoRaWAN Gateway HAT or RAK2245
- ChirpStack v4 on the Pi (K3s edge per engineering plan)
- Ethernet or WiFi backhaul to farm internet
- Handles dozens to hundreds of devices

### Option C — Commercial outdoor gateway

- RAK7268, Mikrotik wAP LR, etc.
- Fastest path to reliable coverage; higher cost

## Gateway BOM (Option B sketch)

| Part | Notes |
|------|-------|
| Raspberry Pi 4 (2GB+) | ChirpStack + gateway bridge |
| SX1302 8-channel HAT | EU868 / US915 per region |
| Outdoor enclosure | Ventilated, weatherproof |
| PoE splitter or 12V supply | Stable power — gateway offline → `GATEWAY_OFFLINE` at 2h |
| LTE fallback (optional) | Farms without reliable broadband |

## Provisioning checklist

1. Flash SD card; install ChirpStack (Docker or native)
2. Register gateway in ChirpStack; note **gateway EUI**
3. Admin creates `lora_gateways` row in LivestokOS with EUI + hashed token
4. Configure gateway packet forwarder → ChirpStack
5. Configure LivestokOS MQTT subscriber or HTTP webhook
6. Register OTAA device profile for `gps_collar_v1` collars
7. Test: collar uplink → reading in DB → map position

## Collar ↔ gateway co-design

- **Same LoRa band** (EU868 vs US915 vs AU915)
- **Spreading factor** — SF7 for shorter airtime (collar battery); gateway must support multi-SF
- **Gateway placement** — elevated, central to paddocks; 12h collar offline often means coverage gap, not dead collar
- **Downlink path** — verify end-to-end geofence breach → ChirpStack queue → collar RX → buzzer

## Not in scope for collar BOM

The gateway is a separate purchase and admin setup. Budget and plan it **before** building multiple collars.
