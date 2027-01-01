#!/bin/bash
# Host tests need Xcode and macOS, but no signing identity or simulator.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d "${TMPDIR:-/tmp}/mathnote-tests.XXXXXXXX")
trap 'rm -rf "$out"' EXIT

xcrun clang++ -std=c++17 -fobjc-arc -framework Foundation \
  -I../android/core -IMathNote/Ink MathNote/Ink/InkEngineBridge.mm \
  ../android/core/ink_core.cpp Tests/BridgeHostTest.mm -o "$out/bridge"
"$out/bridge"

cp Tests/ModelHostTest.swift "$out/main.swift"
xcrun swiftc -swift-version 5 MathNote/Model/{InkModels,InkColor,NotebookStore,NotebookController,Panorama,PaperStack}.swift \
  "$out/main.swift" -o "$out/model"
"$out/model" "$out/store"
