#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
GODOT_BIN="${GODOT:-godot}"

if ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
  echo "[ERROR] Godot executable not found (set GODOT=/path/to/godot)." >&2
  exit 1
fi

mkdir -p build/pc build/mobile

echo "==> [1/2] Exporting PC (Windows Desktop x86_64)..."
"$GODOT_BIN" --headless --path . --export-release "Windows Desktop" "build/pc/山河剑行.exe"
echo "    OK -> build/pc/山河剑行.exe"

echo "==> [2/2] Exporting Mobile (Android arm64-v8a APK)..."
"$GODOT_BIN" --headless --path . --export-debug "Android" "build/mobile/山河剑行-android.apk"
echo "    OK -> build/mobile/山河剑行-android.apk"

ls -lh build/pc/ build/mobile/
