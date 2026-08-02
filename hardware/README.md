# LivestokOS Hardware

Hardware design for LivestokOS, structured to mirror the backend software stack.

The backend treats devices as **typed, codec-driven telemetry sources** connected through **farm LoRa gateways** into an ingest pipeline that drives geofencing, alerts, and the digital twin. Collar firmware must implement the same contracts the software already defines — not invent parallel protocols.

```
hardware/
├── README.md                 ← you are here
├── docs/
│   ├── system-overview.md    End-to-end: collar → gateway → backend
│   ├── roadmap.md            Device family plan (collar, gateway, bolus, tag)
│   ├── collar-v1/
│   │   ├── README.md         Reference GPS collar (v1)
│   │   ├── bom.md            Bill of materials + part validation
│   │   ├── firmware-contract.md   gps_collar_v1 uplink + fPort 10 downlink
│   │   └── power-budget.md   Battery + solar sizing
│   └── gateway/
│       └── README.md         Farm LoRaWAN gateway (ChirpStack edge)
└── firmware/collar-v1/       C firmware (host tests + ESP-IDF skeleton)
```

**Firmware:** see [firmware/collar-v1/README.md](firmware/collar-v1/README.md) — run `make test` without a board.

**Prove without LoRaWAN:** [docs/verification-without-lorawan.md](docs/verification-without-lorawan.md)

**Identity / trust (serial ↔ NFC ↔ QR):** [docs/device-identity-and-trust.md](docs/device-identity-and-trust.md)

**Mechanical:** [mechanical/README.md](mechanical/README.md) — CAD/STL for collar housing.

## Software ↔ hardware alignment

| Backend concept | Hardware counterpart |
|-----------------|---------------------|
| `devices.serial` = DevEUI | LoRa module EUI burned into Heltec ESP32-LoRa |
| `devices.codec` = `gps_collar_v1` | Collar firmware encodes 14-byte binary frames |
| `devices.hardware_type` = `gps_collar` | Farmer pairs as "GPS collar" in app |
| `lora_gateways` registry | Physical gateway with `gateway_eui` + auth token |
| `GeofenceEnforcer` | Requires GPS lat/lng on every uplink |
| `DeterrentCommand` → downlink | Collar listens on LoRaWAN fPort 10 (Class A RX) |
| `FleetHealthWorker` | Collar reports battery %; uplink at least every 12h |
| Behavior labels (grazing, ruminating, …) | **On-collar** ADXL345 classification → behavior byte |

## Reference device: GPS collar v1

The first hardware target is the **GPS LoRa collar** — the device type the backend's `gps_collar_v1` codec and geofence system were written for.

Your proposed BOM is a solid starting point. See [collar-v1/bom.md](docs/collar-v1/bom.md) for part-by-part validation against software requirements and suggested refinements.

**Firmware readiness:** docs cover the backend protocol (~60% of what you need to code). See [collar-v1/firmware-readiness.md](docs/collar-v1/firmware-readiness.md) for gaps and what was added (test vectors, pinout, behavior classifier, ChirpStack profile).

## Build order

1. **Gateway first** — without ChirpStack + registered `lora_gateways` row, collars have nowhere to send data. See [gateway/README.md](docs/gateway/README.md).
2. **Collar prototype** — breadboard Heltec + Neo-6M + ADXL345; implement `gps_collar_v1` uplink; verify decode in backend codec tests.
3. **Downlink + deterrent** — wire piezo buzzer + HV pulse; handle fPort 10 commands; test geofence breach → `return_to_paddock`.
4. **Power + enclosure** — Li-Po, solar charge controller, 3D-printed collar housing; measure real duty cycle.
5. **Field trial** — pair DevEUI in app, bind to cow, draw paddock polygon, validate end-to-end.

## Key backend references

| Topic | Path |
|-------|------|
| GPS collar codec | `backend/apps/livestok_os_ingest/lib/livestok_os/ingest/codec/gps_collar_v1.ex` |
| LoRaWAN downlink | `backend/apps/livestok_os_ingest/lib/livestok_os/lorawan/downlink.ex` |
| Ingest pipeline | `backend/apps/livestok_os_ingest/README.md` |
| Geofence enforcement | `backend/apps/livestok_os_ops/lib/livestok_os/infrastructure/geofence_enforcer.ex` |
| Device pairing docs | `backend/apps/livestok_os_agent/priv/prompts/how_to/pair_devices.md` |
| How devices work | `backend/apps/livestok_os_agent/priv/prompts/how_to/how_devices_work.md` |
