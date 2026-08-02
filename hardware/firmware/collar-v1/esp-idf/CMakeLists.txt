# ESP-IDF project root (flash Heltec WiFi LoRa 32 V3).
# Prerequisites: ESP-IDF v5.x installed and sourced (`get_idf`).
#   cd hardware/firmware/collar-v1/esp-idf
#   idf.py set-target esp32s3
#   idf.py build
#   idf.py -p /dev/ttyUSB0 flash monitor
cmake_minimum_required(VERSION 3.16)
include($ENV{IDF_PATH}/tools/cmake/project.cmake)
project(livestok_collar_v1)
