# Pin map — Heltec WiFi LoRa 32 V3 (collar v1 prototype)

**Status: PROPOSED — verify against your board revision and schematic before PCB.**

Target board: [Heltec WiFi LoRa 32 V3](https://heltec.org/project/wifi-lora-32-v3/) (ESP32-S3 + SX1262).

---

## Bus summary

| Function | Interface | Pins | Notes |
|----------|-----------|------|-------|
| OLED (on-board) | I2C | SDA GPIO41, SCL GPIO42 | Do not conflict; ADXL345 on same bus |
| ADXL345 | I2C | Shared: SDA 41, SCL 42 | Address 0x53 (SDO→VCC) or 0x1D (SDO→GND) |
| Neo-6M GPS | UART | RX GPIO33 ← GPS TX, TX GPIO34 → GPS RX | 9600 baud default |
| Piezo buzzer | GPIO + NPN | GPIO38 | Active buzzer or transistor-driven |
| HV pulse enable | GPIO | GPIO39 | **Through approved driver only** — see BOM safety notes |
| Battery ADC | ADC | GPIO1 (ADC1_CH0) | Voltage divider from Li-Po |
| Fuel gauge (optional) | I2C | Shared bus | MAX17048 @ 0x36 |
| User button | INPUT | GPIO0 | Config / factory reset |
| Status LED | GPIO | On-board | Join + uplink feedback |

---

## Wiring diagram (ASCII)

```
Heltec WiFi LoRa 32 V3
├── I2C bus (41/42)
│   ├── OLED 0x3C (on-board)
│   ├── ADXL345 @ 0x53
│   └── MAX17048 @ 0x36 (optional)
├── UART2 (33/34)
│   └── Neo-6M (VCC 3.3V, GND, TX→33, RX←34)
├── GPIO38 → NPN base → Piezo buzzer → 3.3V
├── GPIO39 → HV driver module IN (isolated)
├── GPIO1  ← Battery divider (100k/100k + 100nF cap)
└── 3.3V rail ← Li-Po via charger module

Solar 5V → TP4056/ charger IN → Li-Po → Heltec VIN/3.3V (per board spec)
```

---

## Neo-6M GPS

| Parameter | Value |
|-----------|-------|
| Baud | 9600 (default; configurable via UBX if needed) |
| Update rate | 1 Hz for fix; power-save between cycles |
| Sentences | `$GPRMC`, `$GPGGA` minimum for lat/lng/speed |
| Fix gate | Require `A` (valid) in RMC before encoding uplink |
| Antenna | Ceramic patch facing sky in collar housing |

---

## ADXL345

| Parameter | Value |
|-----------|-------|
| I2C address | 0x53 (recommended) |
| Range | ±4g (enough for neck motion) |
| Data rate | 50 Hz during active window |
| Power | Low power / standby between windows |

---

## Power rails

| Rail | Source | Load |
|------|--------|------|
| 3.3V | Heltec LDO | ESP32, LoRa, GPS, ADXL345, buzzer |
| Li-Po | 3.7V nominal 1000 mAh | Through charger module |
| Solar | 5V panel → charger | Trickle charge only |

**Measure** total current in each sleep state before finalizing divider values for ADC.

---

## LoRa antenna

- Use factory antenna on Heltec during bench test
- In collar enclosure: keep antenna end exposed, away from GPS module and metal buckle
- Match gateway region (EU868 vs US915) — see [chirpstack-profile.md](chirpstack-profile.md)

---

## Deterrent GPIO (firmware stub v1)

```c
#define PIN_BUZZER   38
#define PIN_HV_EN    39

void deterrent_return_to_paddock(void) {
  buzzer_pattern(2000, 500, 3);   // 3× 500ms @ 2kHz
  delay_ms(200);
  hv_pulse(100);                  // 100ms — tune to welfare spec
}
```

Replace durations after animal welfare review. **HV section requires hardware design review.**

---

## Revision checklist

- [ ] Confirm GPIO41/42 I2C on your Heltec V3 batch
- [ ] Confirm UART2 pins 33/34 not used by LoRa SPI
- [ ] Scope I2C bus capacitance with all devices
- [ ] GPS TTFF measured for power budget
- [ ] Buzzer current ≤ GPIO/transistor rating
