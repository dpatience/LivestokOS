/**
 * Heltec WiFi LoRa 32 V3 pin map — see hardware/docs/collar-v1/pinout.md
 */
#ifndef LIVESTOK_BOARD_H
#define LIVESTOK_BOARD_H

#define BOARD_I2C_SDA_GPIO 41
#define BOARD_I2C_SCL_GPIO 42
#define BOARD_GPS_UART_RX_GPIO 33
#define BOARD_GPS_UART_TX_GPIO 34
#define BOARD_GPS_BAUD 9600
#define BOARD_BUZZER_GPIO 38
#define BOARD_HV_PULSE_GPIO 39
#define BOARD_BATTERY_ADC_GPIO 1
#define BOARD_ADXL345_ADDR 0x53
#define BOARD_STATUS_LED_GPIO 35 /* verify on your Heltec V3 batch */

/** Default uplink period (seconds). Must stay under 12h fleet offline threshold. */
#define BOARD_UPLINK_INTERVAL_S 900

#endif /* LIVESTOK_BOARD_H */
