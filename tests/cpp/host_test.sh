#!/bin/sh
# C++ codec host test against shared/test_vectors.json.
set -eu
cd "$(dirname "$0")/../.."
out="$(mktemp -d)/planechat_host_test"
c++ -std=c++17 -Wall -Wextra -Werror -O2 tests/cpp/host_test.cpp -o "$out"
"$out" shared/test_vectors.json
