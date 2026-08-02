# System overview — hardware to cloud

How LivestokOS hardware fits into the same architecture the backend implements.

## End-to-end data flow

```mermaid
flowchart LR
  subgraph field [Field]
    C[GPS collar v1]
    G[LoRa gateway]
  end

  subgraph edge [Farm edge]
    CS[ChirpStack LNS]
  end

  subgraph cloud [LivestokOS backend]
    ING[LoRaWAN ingest]
    PL[Ingest pipeline]
    GF[Geofence enforcer]
    DL[Downlink dispatcher]
    TWIN[Digital twin]
    AI[Livestock AI]
  end

  subgraph app [Farmer app]
    MAP[Paddock map]
    DEV[Devices / Pair]
  end

  C -->|LoRaWAN uplink| G
  G --> CS
  CS -->|HTTP or MQTT| ING
  ING --> PL
  PL --> GF
  PL --> TWIN
  GF -->|breach| DL
  DL -->|fPort 10 downlink| CS
  CS --> G
  G -->|Class A RX| C
  TWIN --> MAP
  AI --> MAP
  DEV -->|pair + bind| ING
```

## Two hardware products per farm

### 1. GPS collar (end device)

One per animal (or subset for grazing herds). Responsibilities:

- Acquire GPS fix (Neo-6M or successor)
- Classify behavior from accelerometer (ADXL345 → grazing/ruminating/walking/…)
- Encode and uplink `gps_collar_v1` frames over LoRaWAN
- Buffer readings when out of coverage; flush with `stored_reading` flag
- Receive downlink on **fPort 10**; actuate buzzer / HV pulse on geofence breach
- Report battery state of charge (0–100%)

### 2. LoRa gateway (infrastructure)

Typically one per farm (more for large properties). Responsibilities:

- Receive LoRaWAN packets from all collars in range
- Forward uplinks to LivestokOS via HTTP webhook or MQTT (ChirpStack integration)
- Relay downlinks from ChirpStack back to collars
- Registered in backend as `lora_gateways` with `gateway_eui` + bearer token

> **Important:** Pairing a "LoRa gateway" device in the farmer app creates an inventory row only. Radio ingest requires admin provisioning of `lora_gateways`.

## Identity and lifecycle (mirrors software)

```
provision (DevEUI in ChirpStack)
    → pair in app (serial = DevEUI, codec = gps_collar_v1)
    → bind to cow
    → active telemetry + geofence
    → unbind / retire
```

Until **bind**, telemetry is stored but geofence alerts and twin updates do not attach to an animal.

## Virtual fence loop

1. Farmer draws paddock polygon (`keep_in` geofence) in app
2. Collar uplinks GPS position every N minutes
3. Backend `GeofenceEnforcer` checks lat/lng against PostGIS polygon
4. On breach: alert + `DeterrentCommand` (`return_to_paddock`)
5. `DownlinkDispatcher` queues command on ChirpStack (every ~15s)
6. Collar receives byte `0x01` on fPort 10 → triggers deterrent sequence

Collars **cannot** use the HTTP deterrent polling fallback — that path requires JWT auth and is for integrations, not bare LoRa devices.

## Fleet health thresholds (drive power/uplink design)

| Condition | Backend behavior | Hardware implication |
|-----------|------------------|---------------------|
| No uplink 12h | `DEVICE_OFFLINE` alert | Uplink interval + store-and-forward must keep device "seen" |
| Battery < 15% | `LOW_BATTERY` alert | Accurate SOC reporting; size battery for target interval |
| Gateway silent 2h | `GATEWAY_OFFLINE` alert | Gateway needs reliable power and internet |

## Device family roadmap

| Device | Codec | Status |
|--------|-------|--------|
| GPS collar v1 | `gps_collar_v1` | **Current focus** — matches proposed BOM |
| LoRa gateway | (infrastructure) | ChirpStack on Heltec / RPi + SX130x |
| Rumen bolus | `rumen_bolus_v1` | Future — temp + pH, no GPS |
| Ear tag | `json` / NFC scans | Future — identity, optional lightweight telemetry |

See [roadmap.md](roadmap.md) for sequencing.
