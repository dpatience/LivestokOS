# How devices work in LivestokOS — chip vs registered device

## The core idea

A **physical chip** (collar, tag, bolus) sends radio or NFC signals. LivestokOS only treats it as part of your farm when there is a matching row in the **`devices`** table with:

1. **`serial`** — the primary identifier (globally unique)
2. **`hardware_type`** — what kind of hardware (collar, tag, bolus, …)
3. **`farm_id`** — which farm owns it
4. **`cow_id`** (optional but important) — which animal wears it

Until those exist, signals may be ignored, stored without an animal, or auto-create an **unassigned** device.

## What is a "serial" in LivestokOS?

`serial` is the **one id the backend uses to match uplinks to a device**. It can be:

| Source | Example serial | When used |
|--------|----------------|-----------|
| LoRa **DevEUI** | `A840411D4186E0D0` | Chip uplink via farm gateway (`dev_eui` in payload) |
| Supplier / printed label | `NT-0042` | Manual pairing in app if firmware uses this as DevEUI or JSON serial |
| NFC UID | hex from phone tap | Stored as serial if you pair via NFC |
| ISO RFID (passive) | 15-digit ISO tag | Stored in **`iso_tag`** field; `serial` may still be the smart chip DevEUI |

**Rule for farmers:** When pairing, enter the **same identifier the chip uses when it talks to the server**. If unsure, check the supplier label for **DevEUI** or ask support. Scanning NFC fills the serial field — confirm it matches uplinks.

Optional field **`iso_tag`**: passive RFID read in the parlor (ISO 11784/11785). Used for identity at close range alongside the smart chip.

## Two ways a device gets into the system

### Path 1 — Farmer pairs in the app (recommended)

1. **Devices → Pair device**
2. Enter serial (NFC / QR / manual)
3. Choose hardware type
4. Optionally assign to cow
5. Backend: `POST /api/devices` with `{ serial, hardware_type, farm_id from login, optional cow_id }`

This creates a clean record **before** the animal goes to pasture. Livestock AI can also **bind** an existing device to a cow if you give serial + animal name.

### Path 2 — Chip transmits first (auto-provision)

1. Physical gateway receives LoRa packet with `dev_eui`
2. Gateway posts to LivestokOS: `POST /api/lorawan/ingest`
3. If `dev_eui` is unknown, backend **creates** a device:
   - `serial` = dev_eui
   - `hardware_type` = `lora_collar`
   - `farm_id` = gateway's farm
   - `cow_id` = **null** (unassigned)
4. Readings enter the pipeline; **no animal** until you assign in Devices

Farmers see a new **unassigned** device — tap **Assign** and pick the cow.

## What the backend expects when a chip sends signals

### LoRaWAN (main path for collars/boluses)

```
Smart chip → LoRa radio → Farm gateway → Internet → LivestokOS
```

Gateway payload must include:

- **`gateway_eui`** — must match a registered **`lora_gateways`** row (admin-provisioned) with valid auth token
- **`dev_eui`** — matched to `devices.serial`
- **`data`** (base64 raw frame) **or** **`readings`** (already decoded JSON)

Processing steps:

1. Verify gateway belongs to a farm
2. Find or auto-create device by `dev_eui` → `serial`
3. Reject if device is **retired**
4. Decode payload using device **`codec`** (`gps_collar_v1`, `rumen_bolus_v1`, `json`, …)
5. Store **sensor_readings**; if device is **bound** to a cow, update digital twin, geofence, alerts

### NFC / QR scan (identification, not full telemetry)

`POST /api/scans` with `{ tag_value, tag_type: nfc|qr|… }`:

- Resolves tag against device serial, iso_tag, or cow ear-tag number
- Records a **scan event** and updates `last_seen_at`
- **Does not** register a new device — farmer must still **Pair device** in the app

The Pair screen NFC button reads the chip and fills the serial field; submitting the form registers the device.

### HTTP telemetry (alternative)

Authenticated `POST /api/telemetry/ingest` with `serial` in the body — can upsert device and readings (used by integrations/tests).

## Lifecycle (Fleet)

```
provision → bind (to cow) → active → unbind → retire
                ↑                              │
                └──────── rebind ◄─────────────┘
```

| Action | API / UI | Effect |
|--------|----------|--------|
| Register | Devices → Pair | New device on your farm |
| Assign | Devices → Assign / bind API | `cow_id` set — data attributed to animal |
| Unbind | Devices → unlink | Device stays; no longer on that cow |
| Retire | Devices → retire | Status `retired`; uplinks rejected |

Retire when sold, lost, or dead battery. **Never** hard-deleted — history preserved.

## Identity resolution order

When the system sees a tag (scan or lookup), it matches in order:

1. Device **`serial`** on this farm
2. Device **`iso_tag`** on this farm
3. Cow visual **ear-tag number** (`tag_id`)

## Common gaps (what farmers ask about)

**"I paired the tag but no GPS on the map"**
- Device may be **unbound** — assign to cow
- Ear tag / bolus may not send GPS — check hardware type
- Collar may be **offline** (no gateway coverage for 12h+)
- Wrong **serial** paired (NFC UID ≠ DevEUI)

**"The chip works but LivestokOS doesn't know the cow"**
- Auto-provision creates device without cow — **Assign** in Devices

**"I added a gateway in Devices but chips don't connect"**
- Farmer "gateway" device row ≠ **`lora_gateways`** registry — contact admin to provision `gateway_eui` and token

**"Sold the cow — what about the collar?"**
- Livestock AI or Devices: **unbind** + **retire** device, or ask AI to mark animal departed (unbinds devices)

## What Livestock AI should do

- Use `list_devices`, `find_animal`, `bind_device`, `retire_device` for operations
- Use `search_product_help` for step-by-step pairing docs
- Explain **serial = DevEUI** for LoRa chips when farmers ask "what id do I enter?"
- Never describe generic BLE/WiFi pairing — LivestokOS uses **LoRaWAN + farm gateway + serial registry**
