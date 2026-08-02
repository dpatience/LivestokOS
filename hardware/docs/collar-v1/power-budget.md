# Power budget — GPS collar v1

Order-of-magnitude energy planning for 1000 mAh Li-Po + 5V/100 mA solar. Refine with measured current on prototype hardware.

## Backend-driven constraints

| Requirement | Source | Design target |
|-------------|--------|---------------|
| Report battery 0–100% | `gps_collar_v1` byte 10 | Fuel gauge or calibrated ADC |
| Avoid offline alert | 12h silence → `DEVICE_OFFLINE` | Uplink at least every **≤ 10h** (margin) |
| Low battery alert | `< 15%` | Size store for 2–3 days below threshold before dead |
| Geofence latency | Downlink after uplink (Class A) | Uplink interval affects deterrent delay |

## Component current draw (typical, indicative)

| Mode | Neo-6M | ESP32 + LoRa | ADXL345 | Total (approx) |
|------|--------|--------------|---------|----------------|
| GPS active fix | 25–35 mA | 40–80 mA | 0.1 mA | 80–120 mA |
| LoRa TX (SX1262 +17 dBm) | off | 120–130 mA peak | off | ~130 mA (short burst) |
| LoRa RX window | off | 15–25 mA | off | ~20 mA |
| Deep sleep | off | 10–50 µA | 0.1 µA | < 0.1 mA |

*Measure on your specific Heltec board — USB-serial and LEDs add drain during dev.*

## Example duty cycles

### A — Prototype / demo (aggressive)

| Event | Duration | Current | Frequency |
|-------|----------|---------|-----------|
| GPS fix | 60 s | 100 mA | Every 5 min |
| LoRa uplink | 2 s | 130 mA | Every 5 min |
| ADXL345 active | 60 s | 0.15 mA | Every 5 min |
| Deep sleep | remainder | 0.05 mA | — |

Average ≈ 1.5–2.5 mA → **1000 mAh ≈ 16–27 days** (ignoring solar)

### B — Field v1 (balanced)

| Event | Duration | Current | Frequency |
|-------|----------|---------|-----------|
| GPS fix | 30 s | 100 mA | Every 15 min |
| LoRa uplink | 2 s | 130 mA | Every 15 min |
| ADXL345 | 30 s | 0.15 mA | Every 15 min |
| Deep sleep | remainder | 0.05 mA | — |

Average ≈ 0.8–1.2 mA → **1000 mAh ≈ 35–50 days**

### C — Power-critical (solar-dependent)

| Event | Duration | Current | Frequency |
|-------|----------|---------|-----------|
| GPS fix | 20 s | 100 mA | Every 60 min |
| LoRa uplink | 2 s | 130 mA | Every 60 min |
| Deep sleep | remainder | 0.05 mA | — |

Average ≈ 0.4–0.6 mA → **1000 mAh ≈ 70–100 days**

Still meets 12h offline rule with large margin.

## Solar supplement (5V / 100 mA panel)

Assumptions:
- Panel: 0.5 W peak
- Charge efficiency: 70%
- Effective sun: 4 h/day (varies widely by site/season)

Daily harvest ≈ 0.5 W × 4 h × 0.7 = **1.4 Wh** ≈ **380 mAh** at 3.7 V (before losses)

Compare to daily load:
- Scenario B: 1.0 mA × 24 h × 3.7 V ≈ **0.09 Wh/day** (~25 mAh) — solar far exceeds need
- Scenario A: 2.0 mA average ≈ **0.18 Wh/day** — still fine

**Conclusion:** 100 mA solar is ample **if** the panel is unshaded and charge path is efficient. The bottleneck is usually **form factor and shading** on a neck collar, not panel wattage.

## Recommendations

1. **Prototype with 1000 mAh** — validate firmware and behavior classification first
2. **Measure real average current** with INA219 or multimeter logging across 24h pasture sim
3. **Upgrade GPS module** to M8/M10 before optimizing solar — GPS fix dominates energy
4. **Add fuel gauge** — voltage sag under LoRa TX causes false low-battery alerts
5. **Production battery** — 2000 mAh if enclosure allows; extends margin for cold weather (Li-Po derating)

## Sleep strategy (firmware)

```
loop:
  wake
  read ADXL345 (detect motion vs rest — skip GPS if resting > N min)
  if need_fix or motion:
    power GPS → acquire fix → derive speed
  classify behavior from accel window
  encode frame(s)
  lorawan uplink (opens RX for downlink)
  if downlink received: run deterrent
  deep sleep until next timer or accel interrupt
```

Motion-triggered GPS reduces average draw while preserving geofence accuracy when the animal moves.
