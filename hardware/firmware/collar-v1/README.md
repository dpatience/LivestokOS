# LivestokOS collar-v1 firmware

C firmware for the reference GPS LoRa collar. Implements the backend wire contract
(`gps_collar_v1` uplink, fPort 10 downlink) with host-testable modules and an
ESP-IDF entry point for Heltec WiFi LoRa 32 V3.

## Layout

```
collar-v1/
├── include/          Public headers (codec, behavior, NMEA, deterrent, …)
├── src/
│   ├── codec/        gps_collar_v1 encode/decode
│   ├── behavior/     rule-based classifier v0
│   ├── deterrent/    fPort 10 command handler
│   ├── sensors/      Neo-6M NMEA parser
│   ├── storage/      offline ring buffer
│   └── app/          duty cycle + host simulator
├── test/             golden-vector unit tests
├── esp-idf/          ESP32-S3 project (flash when IDF installed)
└── Makefile          host build (gcc) — no ESP-IDF required
```

## Host build (develop without hardware)

Requires `gcc` and `make` (already on most Linux systems).

```bash
cd hardware/firmware/collar-v1
make test    # golden vectors + module tests
make sim     # smoke-run duty cycle + downlink stub
```

Tests assert byte-exact frames from `hardware/docs/collar-v1/test-vectors.md`,
matching `backend/.../codec/gps_collar_v1.ex`.

## ESP-IDF build (Heltec board)

1. Install [ESP-IDF v5.x](https://docs.espressif.com/projects/esp-idf/en/latest/esp32s3/get-started/)
2. `get_idf` (or source `export.sh`)
3. Build:

```bash
cd hardware/firmware/collar-v1/esp-idf
idf.py set-target esp32s3
idf.py build
idf.py -p /dev/ttyUSB0 flash monitor
```

Current `app_main.c` runs the collar cycle with **stub radio/GPS/GPIO**.
Next hardware wiring steps are listed below.

## Wire contract (summary)

| Item | Value |
|------|-------|
| Uplink fPort | 1 |
| Payload | 14 × N byte `gps_collar_v1` frames |
| Downlink fPort | 10 |
| Commands | `0x01` return_to_paddock, `0x02` audio, `0x03` pulse |
| Device serial | LoRaWAN DevEUI |
| App codec | `gps_collar_v1` |

Docs: `hardware/docs/collar-v1/firmware-contract.md`

## Implementation status

| Module | Host | On-device |
|--------|------|----------|
| `gps_collar_v1` codec | ✅ tested | ✅ linked |
| Behavior classifier | ✅ tested | ✅ linked |
| NMEA parser | ✅ tested | ⬜ UART feed TBD |
| Offline storage | ✅ tested | ✅ linked |
| Deterrent handler | ✅ tested | ⬜ GPIO TBD |
| Collar duty cycle | ✅ sim | ✅ loop stub |
| LoRaWAN OTAA / Class A | — | ⬜ next |
| ADXL345 I2C | — | ⬜ next |
| Deep sleep / battery ADC | — | ⬜ next |

## Next hardware integration

1. UART Neo-6M → `gps_nmea_feed()`
2. I2C ADXL345 → fill accel window for `collar_run_cycle`
3. LoRaWAN stack (ESP LoRaWAN / RadioLib port) — OTAA, uplink fPort 1, RX fPort 10
4. GPIO buzzer + HV enable per `board.h`
5. Deep sleep for `BOARD_UPLINK_INTERVAL_S` (900 s default)

## Pairing reminder

After first uplink, set device in LivestokOS:

- `serial` = DevEUI  
- `hardware_type` = prefer `lora_collar` until downlink dispatcher accepts `gps_collar`  
- `codec` = `gps_collar_v1`  
- bind to cow  
