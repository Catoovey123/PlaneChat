#!/bin/sh
# Host-test the ESP32 protocol header without any ESP32 toolchain.
set -e
cd "$(dirname "$0")"
CXX="${CXX:-c++}"
"$CXX" -std=c++17 -Wall -Wextra -o /tmp/planechat_host_test host_test.cpp
/tmp/planechat_host_test ../../shared/test_vectors.json
