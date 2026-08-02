# Device identity & trust — serial, NFC, QR, backend

Answers three questions:

1. How do we know random hardware cannot talk to LivestokOS?
2. How does firmware get a serial that matches NFC / QR?
3. How should those identities be linked in the backend?

---

## Short answers

| Question | Today | Target |
|----------|-------|--------|
| Who can ingest? | Anyone with a **farm gateway token** or **user JWT** — not the collar itself | Same, plus **only known/claimed devices**; later LoRaWAN MIC / device keys |
| Collar serial | Firmware uses LoRa **DevEUI** (or a burned manufacturing ID) | **One canonical ID** = DevEUI; NFC + QR are **aliases** that resolve to it |
| NFC / QR | Pair screen can put NFC UID into `devices.serial` — often **wrong** if radio uses DevEUI | NFC/QR **look up** the pre-registered device; they do not become the radio id |

---

## 1. What stops “another hardware” from sending data?

### Current trust boundary

```
Untrusted internet
       │
       ▼
POST /api/lorawan/ingest
  requires: gateway_eui + Bearer gateway token (SHA-256 hashed in DB)
       │
       ▼
dev_eui in body → devices.serial
  unknown DevEUI → AUTO-CREATE on that farm   ← open door
       │
       ▼
decode + store readings (+ geofence if bound)
```

Or:

```
User JWT → POST /api/telemetry/ingest
  upserts by serial in body   ← also open if JWT leaks
```

**What is protected today**

- Random internet stranger **without** a gateway token or JWT cannot ingest.
- Gateway tokens are admin-issued, hashed at rest, rotatable.
- Retired devices are rejected on the LoRa path.

**What is NOT protected today**

- Anyone who steals a **gateway token** can invent DevEUIs and push fake GPS/behavior.
- Unknown DevEUIs **auto-provision** onto the gateway’s farm.
- Collars do **not** sign payloads — the backend trusts the gateway after token check.
- There is **no per-collar password/HMAC** in LivestokOS yet.

So: we do **not** yet prove “this exact physical collar.” We prove “this request came through a registered farm gateway (or a logged-in user).”

### Hardening ladder (backend + ops)

| Step | Change | Effect |
|------|--------|--------|
| A | Disable open auto-provision in production | Unknown DevEUI → reject until paired |
| B | Enforce `device.farm_id == gateway.farm_id` | No cross-farm serial spoof |
| C | Pair before first accept | Farmer/NFC/QR must claim device first |
| D | ChirpStack OTAA (AppKey) | LoRaWAN MIC proves the radio joined with keys — best RF-side auth |
| E | Optional payload HMAC for HTTP/WiFi collars | End-device auth when not using LNS |

Firmware alone cannot close the “spoof DevEUI” hole; the **network server + pairing policy** must.

---

## 2. Where does the serial come from? (firmware ↔ NFC ↔ QR)

### Rule: one radio identity, many labels

```
┌──────────────────────────────────────────────┐
│  Canonical ID (what ingest matches)          │
│  = LoRaWAN DevEUI  (16 hex chars)            │
│  stored as devices.serial (today)            │
│  burned in Heltec / module OTP — firmware    │
│  reads it at boot; never invents a random id │
└──────────────────────────────────────────────┘
          ▲              ▲              ▲
          │              │              │
     printed QR     NFC tag UID    packaging label
     (encodes       (alias —       (same DevEUI
      DevEUI or      maps TO         or claim URL)
      claim URL)     DevEUI)
```

### Firmware responsibility

1. At boot, read **hardware DevEUI** from the LoRa module (or factory-written NVS).
2. Use that string for every uplink identity (ChirpStack device / future HTTP `serial`).
3. Do **not** use NFC UID as the LoRa identity unless manufacturing deliberately programs them equal (unusual).

Example (conceptual):

```c
/* Pseudocode — Heltec / ESP LoRaWAN stack */
void collar_identity_init(char out_deveui[17]) {
  // From LoRaWAN stack or eFuse / NVS written at factory
  lorawan_get_deveui(out_deveui);  // e.g. "A840411D4186E0D0"
}
```

### NFC responsibility

NFC on the collar (or a sticker) carries either:

| NFC content | Use |
|-------------|-----|
| **NDEF text / URI** with DevEUI or `https://app…/pair?d=A840…` | Best — phone reads **same id** as radio |
| **Tag UID only** (empty NDEF) | Pair UI gets a different hex — must be stored as **alias**, not as `serial` |

### QR responsibility

Printed QR should encode the **same DevEUI** (or pair URL containing it), not a separate random code unless that code is registered as an alias.

```
Recommended QR payload:
  https://app.livestokos.example/devices/pair?serial=A840411D4186E0D0

Or plain text:
  A840411D4186E0D0
```

### Factory / manufacturing flow (how they stay equal)

```
1. Module has DevEUI (factory)
2. Flash firmware (reads DevEUI)
3. Print QR with that DevEUI
4. Program NFC NDEF with same DevEUI (or pair URL)
5. Admin/factory row: devices.serial = DevEUI, aliases = nfc_uid (optional)
6. Farmer scans NFC/QR → app looks up device → bind to cow
7. First LoRa uplink matches same serial → data attaches
```

If step 4 is skipped and the farmer pairs with **tag UID**, uplinks with DevEUI will create a **second** device — map looks empty. Docs already warn about this; the link model below fixes it.

---

## 3. How to structure linking in the backend

### Today (overloaded)

```
devices.serial = whatever was typed/scanned at pair
                OR auto-created DevEUI from first uplink
```

One field, three meanings → collisions and wrong pairing.

### Target model

Keep `devices.serial` as **canonical DevEUI** (radio id). Add an identifiers table (or `metadata` aliases until migrated):

```
device_identifiers
  id
  device_id          → devices.id
  farm_id
  kind               ∈ { deveui, nfc_uid, qr_code, mfg_serial, iso_tag }
  value              (normalized uppercase hex / string)
  unique (farm_id, kind, value)   — or global unique for deveui
```

Resolution for any scan / pair / ingest:

```
input (NFC UID | QR text | DevEUI)
    → find device_identifiers.value
    → device
    → if ingest: require device.farm_id == gateway.farm_id
    → if unknown DevEUI in prod: REJECT (or quarantine unclaimed)
```

### Pair API shape (recommended)

```http
POST /api/devices/claim
{
  "claim": "A840411D4186E0D0",   // from QR or NFC NDEF
  "claim_type": "qr" | "nfc_uid" | "deveui",
  "cow_id": 123                  // optional bind
}
```

Server:

1. Resolve identifier → device (must already exist from factory/admin **or** create with `serial=DevEUI` only when `claim_type=deveui`).
2. If `nfc_uid` and no row → **do not** set `serial = nfc_uid`; return error “register DevEUI / print label first” or store alias after user confirms DevEUI from packaging.
3. Set `farm_id`, bind cow, set `codec=gps_collar_v1`.

### Ingest rules (recommended production)

```
lorawan ingest:
  authenticate gateway token
  resolve device by dev_eui == serial OR identifiers.deveui
  if missing → 404 unknown_device   # no auto-create in prod
  if device.farm_id != gateway.farm_id → 403
  if retired → 403
  else accept
```

### Link diagram

```mermaid
flowchart TB
  subgraph physical [Physical collar]
    FW[Firmware reads DevEUI]
    NFC[NFC NDEF = DevEUI or pair URL]
    QR[QR = DevEUI or pair URL]
  end

  subgraph backend [LivestokOS]
    D[devices.serial = DevEUI]
    A[device_identifiers aliases]
    G[lora_gateways token]
    I[Ingest]
  end

  FW -->|uplink DevEUI| I
  G -->|auth| I
  I -->|match serial| D
  NFC -->|pair claim| A
  QR -->|pair claim| A
  A --> D
```

---

## 4. What firmware / hardware / backend each own

| Layer | Owns |
|-------|------|
| **Firmware** | Read DevEUI; never change it; put it in LoRaWAN / dump JSON `serial` |
| **Mechanical / print** | QR + NFC programmed with **that same DevEUI** |
| **Factory / admin** | Pre-create `devices` + aliases; issue gateway tokens |
| **Farmer app** | Claim/bind via QR/NFC → resolve aliases → assign cow |
| **Backend ingest** | Gateway auth + known device + farm match |

---

## 5. Practical checklist for LivestokOS now

**Firmware (no LoRa yet)**

- [x] Host dump uses a `serial` field (`make dump SERIAL=…`)
- [ ] On device: set `serial` from real module DevEUI once Heltec is wired
- [ ] Document on label: “Serial = DevEUI printed here”

**Mechanical / packaging**

- [ ] Laser/print DevEUI on housing
- [ ] QR → same DevEUI
- [ ] NFC NDEF text/URI → same DevEUI (preferred over bare UID)

**Backend (next software work)**

- [ ] Prod flag: `LORAWAN_AUTO_PROVISION=false`
- [ ] Farm match on gateway↔device
- [ ] `device_identifiers` (or metadata aliases) for NFC/QR
- [ ] Pair/claim endpoint that resolves aliases without overwriting DevEUI

Until those land: **pair with DevEUI only**; treat NFC UID as a convenience that must equal DevEUI or be verified against the printed label.
