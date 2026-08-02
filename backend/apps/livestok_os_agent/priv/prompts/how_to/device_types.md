# Device types in LivestokOS — what each one is and how they differ

LivestokOS tracks **IoT chips** (collars, tags, boluses) and **LoRa gateways** separately. A physical chip is not useful in the app until the backend knows its **serial** and (usually) which **animal** wears it.

## The four types you pick when pairing in the app

When you tap **Devices → Pair device**, you choose a **hardware type**. This tells the farm (and Livestock AI) what kind of hardware you installed. It does **not** automatically configure how raw radio signals are decoded — that is the separate **codec** field on the device record (usually set by support or auto-defaults).

| App label | `hardware_type` value | What it is | Typical data |
|-----------|----------------------|------------|--------------|
| GPS collar / necktag | `gps_collar` | Collar on the neck with GPS + behavior | Location, speed, grazing/ruminating/walking, battery |
| Ear tag | `ear_tag` | Smart ear tag (may be NFC-readable) | Presence scans, sometimes lightweight telemetry |
| Rumen bolus | `rumen_bolus` | Swallowed sensor in the rumen | Core temperature, rumen pH, battery (no GPS) |
| LoRa gateway | `gateway` | **Misleading label in the farmer app** — see gateways section below |

## How types actually behave in LivestokOS (backend truth)

**Important:** LivestokOS decides how to **decode radio payloads** from the device's **`codec`**, not from `hardware_type` alone.

Supported codecs:

| Codec | Used for | What it decodes |
|-------|----------|-----------------|
| `json` | Pre-decoded payloads from a gateway | Pass-through JSON readings |
| `gps_collar_v1` | Reference GPS collar firmware | 14-byte binary frames: lat/lng, speed, battery, behavior |
| `rumen_bolus_v1` | Rumen bolus firmware | 6-byte binary: temperature, pH, battery |
| `cayenne_lpp` | Generic LoRa sensors | Cayenne LPP format |

So:

- A **GPS collar** should eventually have `codec: gps_collar_v1` (or send pre-decoded JSON).
- A **rumen bolus** should have `codec: rumen_bolus_v1`.
- An **ear tag** often has `codec: json` or is identified by **NFC/RFID scans** rather than continuous GPS.

### Auto-provisioned LoRa devices

When a chip **first transmits** through your farm's LoRa gateway and was never paired in the app, LivestokOS **auto-creates** a device with:

- `serial` = the chip's **LoRa DevEUI** (hex id from the radio module)
- `hardware_type` = `lora_collar` (internal name, not the app dropdown)
- `codec` = `json` (default)

You still need to **assign it to a cow** in Devices (or ask Livestock AI to bind it) before location alerts and the digital twin fully attribute data to that animal.

### GPS collar vs ear tag vs bolus — farmer-facing differences

**GPS collar / necktag**
- Best for: paddock maps, geofence alerts, grazing time, live cow locations on the Paddocks screen.
- Needs: LoRa gateway coverage (or another ingest path) so uplinks reach the server.
- Pairing serial: use the **DevEUI** printed on the device or in the supplier app — this must match what the gateway sends as `dev_eui`.

**Ear tag**
- Best for: identifying an animal at close range (NFC tap with your phone), walk-through RFID if `iso_tag` is set.
- May not send GPS — map position comes from paddock **assignment**, not the tag.
- Pairing serial: NFC UID, QR on the tag, or supplier serial — **must match** what scans/uplinks use.

**Rumen bolus**
- Best for: health monitoring (temperature, rumen pH), heat detection support — **not** for map tracking.
- No GPS in the reference codec — do not expect the animal on the paddock map from bolus data alone.
- Pairing: register bolus serial/DevEUI; assign to the cow that swallowed it.

**LoRa gateway (radio receiver)**
- **Not the same as pairing a "gateway" device in the farmer app.**
- Real gateways are registered in LivestokOS as **`lora_gateways`** (admin/support setup): `gateway_eui` + auth token.
- The gateway forwards chip uplinks to `POST /api/lorawan/ingest`.
- Choosing "LoRa gateway" in **Devices → Pair** creates a **device row** for inventory — it does **not** activate radio ingest. Ask your administrator to provision the physical gateway.

## Device status (what you see in the app)

| Status | Meaning |
|--------|---------|
| `online` | Active; seen recently |
| `offline` | No signal for ~12 hours (fleet health worker) |
| `retired` | Removed from service — **uplinks are rejected** |

Retiring is a soft delete: history is kept; support can reactivate.

## Bound vs unbound

| State | What happens |
|-------|--------------|
| **Unbound** (no animal) | Telemetry is stored but **not** tied to a cow — no geofence alerts, no digital twin updates for an animal |
| **Bound** (assigned to cow) | Readings attach to that animal — map, alerts, consult, and Livestock AI see live data |

Always **pair/register** then **assign to animal** (same step or later on the Devices list).

## What Livestock AI should tell farmers

- Explain types in **LivestokOS terms** (serial, bind, codec, LoRa gateway) — not generic IoT advice.
- If a chip sends data but the farmer paired a **different serial** (e.g. NFC UID vs DevEUI), explain they must register the **same id the backend receives**.
- For gateway setup, direct them to **administrator/support**, not the farmer Pair screen alone.
