#!/bin/sh
# Host-test the ESP32 relay core (no Arduino/NimBLE/hardware needed).
set -eu
cd "$(dirname "$0")"
out="$(mktemp -d)/planechat_esp32_relay_test"
c++ -std=c++17 -Wall -Wextra -Werror -O2 host_test.cpp -o "$out"
"$out"
