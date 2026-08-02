# Bill of materials — GPS collar v1

Validation of the proposed parts against LivestokOS software requirements, with notes and alternatives.

## Summary verdict

| Part | Verdict | Notes |
|------|---------|-------|
| ESP32-LoRa (Heltec) | ✅ Good fit | LoRaWAN end-device; DevEUI = `devices.serial` |
| u-blox Neo-6M | ⚠️ Acceptable for v1 | Works; consider M8/M10 for lower power + better accuracy |
| ADXL345 | ✅ Good fit | Used **on-collar** for behavior — backend expects pre-classified code |
| 1000 mAh Li-Po | ⚠️ Tight | OK for prototype; field deployment may need 2000–3000 mAh |
| 5V / 100 mA solar | ⚠️ Marginal | Supplement only; size panel for local insolation |
| Piezo + HV pulse | ✅ Good fit | Maps to downlink `audio_warning` (0x02) and `pulse` (0x03) |
| 3D-printed PLA/PETG | ✅ Good fit | Mechanical; PETG preferred for UV/outdoor |

---

## Core electronics

### Microcontroller — ESP32-LoRa (Heltec)

**Role:** LoRaWAN radio, application processor, deterrent GPIO, sensor bus master.

**Software alignment:**
- LoRa **DevEUI** becomes `devices.serial` when paired or auto-provisioned
- Must implement **LoRaWAN Class A** for downlink receive windows (virtual fence)
- ChirpStack OTAA provisioning; keys stored in NVS

**Suggested boards:**
- Heltec WiFi LoRa 32 (V3) — ESP32-S3 + SX1262, common in ChirpStack tutorials
- Heltec Wireless Stick Lite — smaller form factor for collar prototype

**Check before buy:**
- Regional band (EU868 / US915 / AU915) matches gateway and ChirpStack config
- DevEUI / AppEUI / AppKey documented for ChirpStack device profile

---

### GPS/GNSS — u-blox Neo-6M

**Role:** Lat/lng + speed for `gps_collar_v1` bytes 0–9.

**Software alignment:**
- Backend expects **encoded coordinates**, not NMEA strings
- Speed in frame is **cm/s** (uint16); derive from GPS ground speed or position delta
- Geofence uses PostGIS polygon containment — fix accuracy affects false breach rate

**Pros (v1 prototype):**
- Cheap, well-documented, UART interface
- Adequate for paddock-scale geofencing (±2–5 m typical)

**Cons (production):**
- Higher power than u-blox M8/M10 with power save modes
- Slower cold start; longer time-to-first-fix drains battery
- No built-in dead reckoning

**Alternatives to evaluate:**
| Module | Why consider |
|--------|--------------|
| u-blox NEO-M8N | Lower power, faster fix, still UART |
| u-blox MAX-M10S | Very low power, good for collar duty cycles |
| L76K (Quectel) | Low cost, dual-frequency options on some variants |

**Wiring:** UART to ESP32 (avoid sharing with USB if possible). Enable pin for duty-cycled fixes.

---

### Accelerometer — ADXL345 (3-axis)

**Role:** On-collar behavior classification → `gps_collar_v1` bytes 11–12.

**Software alignment — critical:**

The backend **does not** classify behavior from raw accelerometer data. The 14-byte frame carries:

```
byte 11  behavior code (0–6)
byte 12  confidence (0–100%)
```

Behavior codes (from `gps_collar_v1.ex`):

| Code | Label |
|------|-------|
| 0 | unknown |
| 1 | grazing |
| 2 | ruminating |
| 3 | walking |
| 4 | resting |
| 5 | idle |
| 6 | running |

Firmware must run a classifier (rule-based threshold model for v1; ML later) on ADXL345 samples and emit the code + confidence. Raw accel is **not** in the reference codec — only useful if switching to `cayenne_lpp` (larger payloads, different integration path).

**Interface:** I2C (address 0x53 or 0x1D). Sample at 25–50 Hz during active windows; aggregate to 1 behavior label per uplink interval.

---

### Battery — 1000 mAh Li-Po

**Role:** Primary energy store; SOC reported as byte 10 (0–100%).

**Software alignment:**
- `< 15%` triggers `LOW_BATTERY` server alert
- Uplink gap `> 12h` triggers `DEVICE_OFFLINE` — power design must support target interval

**1000 mAh assessment:**

| Scenario | Rough estimate | Verdict |
|----------|----------------|---------|
| Prototype (5 min GPS + 15 min uplink, no solar) | 3–7 days | OK for bench + short field test |
| Production (hourly uplink, solar assist) | Depends on duty cycle | Often marginal |
| Production (no solar, daily uplink) | Weeks possible with aggressive sleep | Tight |

**Recommendation:**
- **v1 prototype:** 1000 mAh is fine
- **Field deployment:** plan 2000–3000 mAh or reduce GPS/radio duty cycle aggressively
- Add **fuel gauge** (MAX17048 or coulomb counting) — voltage-only SOC is inaccurate under load

---

### Solar panel — 5V / 100 mA

**Role:** Trickle/supplement charge; not referenced in backend (no solar telemetry field).

**Assessment:**
- 100 mA × 5V = 0.5 W peak — meaningful only with many hours of sun and low average load
- Must use proper **Li-Po charge controller** (e.g. TP4056 with protection, or MPPT for larger panels)
- Panel on collar top; cable strain relief in 3D enclosure

**Sizing guide (order-of-magnitude):**
- Estimate average collar draw (see [power-budget.md](power-budget.md))
- Target panel that delivers 1.5–2× average daily consumption in worst-month insolation for your latitude

---

## Virtual fence / deterrent

### Piezo buzzer + HV pulse unit

**Role:** Actuate on LoRaWAN downlink commands.

**Software alignment** (`downlink.ex`):

| Command | Code | Typical use |
|---------|------|-------------|
| `return_to_paddock` | 0x01 | Auto-issued on geofence breach |
| `audio_warning` | 0x02 | Explicit audio deterrent |
| `pulse` | 0x03 | HV tactile deterrent |

Geofence auto-enforcement queues **`return_to_paddock` only**. Firmware should map `0x01` to your full deterrent sequence (e.g. buzzer then pulse, timed escalation).

**Hardware notes:**
- Piezo buzzer: direct GPIO + transistor; consider 2–4 kHz tone burst pattern
- HV pulse: existing livestock collar designs use capacitive discharge across electrodes — **safety and animal welfare review required** before field use; comply with local regulations
- Isolate HV section from GPS/antenna (noise) and LoRa RX window timing (don't pulse during downlink receive)

**Missing from BOM (add):**
- High-voltage driver circuit (transformer/boost + storage cap) if building custom pulse
- Protection diodes, current limit, fail-safe timeout in firmware

---

## Mechanical

### Collar housing — 3D-printed PLA/PETG

**Role:** Enclosure, antenna clearance, cow comfort, weather resistance.

**Recommendations:**
- **PETG** or **ASA** for UV and temperature swing; PLA creeps in heat
- Two-part clam shell: electronics bay + strap channels
- External GPS patch antenna window (or keep Neo-6M ceramic antenna oriented upward)
- LoRa antenna clearance per Heltec board layout — don't metal-shield the stick antenna
- IP54+ target: gasket groove, sealed USB charge port (magnetic/pogo only in production)
- Weight target: minimize — neck load affects behavior classification baseline

**Strap:** Not in original BOM — add UV-stable nylon or rubber collar strap with breakaway safety (snag release).

---

## Additional parts (not in original list)

| Part | Purpose |
|------|---------|
| Li-Po charger IC / module | Safe solar + USB charging |
| Fuel gauge (MAX17048) | Accurate battery % for frame byte 10 |
| Level shifter (if needed) | 3.3V UART/I2C compatibility |
| Watchdog / reset circuit | Field reliability |
| Test points | SWD/UART for firmware update |
| Conformal coating | Moisture protection on PCB |

---

## Procurement checklist

- [ ] Heltec board — correct LoRa band for farm region
- [ ] Neo-6M (or M8) — 3.3V variant with backup capacitor optional
- [ ] ADXL345 breakout — I2C, 3.3V
- [ ] 1000 mAh Li-Po (903450 or similar flat pack for collar form)
- [ ] 5V solar panel + charge controller
- [ ] Piezo buzzer (5V or driven)
- [ ] HV pulse driver components (design TBD — welfare review)
- [ ] PETG filament, stainless hardware, collar strap
- [ ] Gateway hardware (separate BOM in [gateway/README.md](../gateway/README.md))
