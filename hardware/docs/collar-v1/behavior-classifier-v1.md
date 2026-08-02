# Behavior classifier v1 (on-collar)

The backend **does not** classify accelerometer data. Collar firmware must emit `behavior` (byte 11) and `confidence` (byte 12) in each `gps_collar_v1` frame.

This document defines a **rule-based v0 classifier** sufficient for firmware v1. Replace with ML later without changing the wire format if codes stay 0–6.

---

## Input

- ADXL345 samples at **50 Hz** for **30 seconds** before each uplink window (1500 samples)
- Also use **GPS speed** from latest fix (m/s) as override signal

## Output

```c
typedef struct {
  uint8_t behavior;     // 0–6
  uint8_t confidence;   // 0–100
} behavior_result_t;
```

---

## Feature extraction (per window)

Compute on each axis, then aggregate:

| Feature | Formula |
|---------|---------|
| `mean_mag` | mean(√(x²+y²+z²)) |
| `std_mag` | std dev of magnitude |
| `dominant_freq` | Peak in 0.2–2 Hz band (simple zero-crossing or FFT bin) |
| `pct_low_motion` | % samples with \|mag − 1g\| < 0.05g |
| `speed_mps` | From GPS (0 if no fix) |

Neck-mounted collar: gravity vector rotates; use **magnitude** features primarily, not raw axis thresholds.

---

## Decision tree (evaluate in order)

```
1. IF speed_mps > 1.5          → RUNNING (6), confidence 85+
2. ELIF speed_mps > 0.4        → WALKING (3), confidence 80+
3. ELIF std_mag > 0.15g AND dominant_freq in 0.8–1.5 Hz
                               → GRAZING (1), confidence 70+
4. ELIF std_mag < 0.05g AND pct_low_motion > 85%
                               → RESTING (4) or RUMINATING (2) — see step 5
5. ELIF std_mag in 0.05–0.12g AND dominant_freq in 0.2–0.5 Hz (chewing rumination)
                               → RUMINATING (2), confidence 65+
6. ELIF std_mag < 0.08g        → RESTING (4), confidence 60+
7. ELIF std_mag < 0.12g        → IDLE (5), confidence 50+
8. ELSE                        → UNKNOWN (0), confidence 30
```

Tune thresholds on real neck-collar data; values above are starting points from literature on collar-mounted accelerometry.

---

## GPS speed overrides

When GPS fix is valid (`A` in RMC):

- Speed trumps accel for **walking** vs **running**
- If speed < 0.1 m/s but accel says walking, prefer **idle/grazing** (GPS drift)

When no GPS fix:

- Classify from accel only; set confidence = min(confidence, 60)
- Set behavior to UNKNOWN if std_mag unreliable (sensor error)

---

## Confidence scaling

```
confidence = base_from_tree
if (no_gps_fix) confidence = min(confidence, 60)
if (sample_count < 500) confidence = min(confidence, 40)
if (battery_pct < 10) confidence = min(confidence, 50)  // optional derate
```

---

## Mapping to backend labels

| Code | Backend `behavior_label` |
|------|--------------------------|
| 0 | unknown |
| 1 | grazing |
| 2 | ruminating |
| 3 | walking |
| 4 | resting |
| 5 | idle |
| 6 | running |

Must match exactly — used by digital twin, grazing coach, and downsampler.

---

## Sampling schedule (tie to uplink)

| Uplink interval | Accel window | Notes |
|-----------------|--------------|-------|
| 15 min | Last 30 s before uplink | Default balanced mode |
| 5 min | Last 30 s | Demo / high-res |
| 60 min | Last 60 s | Low power |

Between windows: ADXL345 in low-power mode; wake on timer or motion interrupt (± threshold on magnitude).

---

## Validation plan

1. Record accel + GPS logs from collar on stationary desk → expect RESTING/IDLE
2. Walk with collar → WALKING at confidence 80+
3. Mimic chewing (repeated small rotation) → RUMINATING
4. Pasture trial with video sync → compare labels to manual ethogram

---

## Future v2 (not required for first firmware)

- TinyML model (TensorFlow Lite Micro) on ESP32-S3
- Per-animal baseline calibration stored in NVS
- Separate behavior per uplink vs aggregated daily counts (backend handles aggregation)
