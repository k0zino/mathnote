#!/usr/bin/env bash
# Host test for the NAPI wrapper (ink_napi.cpp) against the shared C++ ink core.
# Usage: bash harmony/tools/host_test/run_host_test.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
HARMONY_ROOT="$(cd "$HERE/../.." && pwd)"
REPO_ROOT="$(cd "$HARMONY_ROOT/.." && pwd)"
CORE_DIR="$REPO_ROOT/android/core"
OUT_DIR="${MATHNOTE_HOST_TEST_OUT:-/Volumes/data/toolchains/harmony/host-test-build}"
CXX="${CXX:-c++}"

mkdir -p "$OUT_DIR"
"$CXX" -std=c++17 -O1 -g -Wall -Wextra \
  -I"$HERE/fake_napi" \
  -I"$HERE" \
  -I"$CORE_DIR" \
  "$HERE/host_test.cpp" \
  "$HERE/fake_napi/fake_napi.cpp" \
  "$HARMONY_ROOT/entry/src/main/cpp/ink_napi.cpp" \
  "$CORE_DIR/ink_core.cpp" \
  -o "$OUT_DIR/ink_napi_host_test"

"$OUT_DIR/ink_napi_host_test"
