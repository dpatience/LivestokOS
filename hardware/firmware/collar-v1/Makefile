# Host build — unit tests + simulator (no ESP-IDF required).
# Usage:
#   make test
#   make sim
#   make all

CC      ?= gcc
CFLAGS  ?= -std=c11 -Wall -Wextra -Werror -O2 -g
CPPFLAGS = -Iinclude
LDFLAGS  = -lm

SRC_LIB = \
	src/codec/gps_collar_v1.c \
	src/behavior/behavior.c \
	src/deterrent/deterrent.c \
	src/sensors/gps_nmea.c \
	src/storage/storage.c \
	src/app/collar_cycle.c

TEST_SRC = \
	test/test_main.c \
	test/test_codec.c \
	test/test_behavior.c \
	test/test_deterrent.c \
	test/test_nmea.c \
	test/test_storage.c

BUILD = build
TEST_BIN   = $(BUILD)/test_collar
SIM_BIN    = $(BUILD)/sim_collar
DUMP_BIN   = $(BUILD)/dump_json
DECODE_BIN = $(BUILD)/decode_hex

.PHONY: all test sim dump decode clean

all: test sim dump

$(BUILD):
	mkdir -p $(BUILD)

$(TEST_BIN): $(SRC_LIB) $(TEST_SRC) | $(BUILD)
	$(CC) $(CFLAGS) $(CPPFLAGS) -o $@ $(SRC_LIB) $(TEST_SRC) $(LDFLAGS)

$(SIM_BIN): $(SRC_LIB) src/app/host_main.c | $(BUILD)
	$(CC) $(CFLAGS) $(CPPFLAGS) -o $@ $(SRC_LIB) src/app/host_main.c $(LDFLAGS)

$(DUMP_BIN): $(SRC_LIB) src/app/dump_json.c | $(BUILD)
	$(CC) $(CFLAGS) $(CPPFLAGS) -o $@ $(SRC_LIB) src/app/dump_json.c $(LDFLAGS)

$(DECODE_BIN): src/codec/gps_collar_v1.c src/app/decode_hex.c | $(BUILD)
	$(CC) $(CFLAGS) $(CPPFLAGS) -o $@ src/codec/gps_collar_v1.c src/app/decode_hex.c $(LDFLAGS)

test: $(TEST_BIN)
	./$(TEST_BIN)

sim: $(SIM_BIN)
	./$(SIM_BIN)

# JSON for POST /api/telemetry/ingest — no LoRaWAN required
dump: $(DUMP_BIN)
	./$(DUMP_BIN) $(SERIAL) | tee $(BUILD)/sample_ingest.json
	@echo "Wrote $(BUILD)/sample_ingest.json — curl with farm JWT to /api/telemetry/ingest"

# Decode a hex frame: make decode HEX=FFFECBAE00379718002A57015C01
decode: $(DECODE_BIN)
	@test -n "$(HEX)" || (echo "usage: make decode HEX=<gps_collar_v1 hex>"; exit 2)
	./$(DECODE_BIN) "$(HEX)"

clean:
	rm -rf $(BUILD)
