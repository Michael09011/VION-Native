#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d -t vion-icon); trap 'rm -rf "$work"' EXIT
swift scripts/generate-icon.swift "$work/icon.png"
mkdir -p "$work/VION.iconset"
for n in 16 32 128 256 512; do
 sips -z "$n" "$n" "$work/icon.png" --out "$work/VION.iconset/icon_${n}x${n}.png" >/dev/null
 twice=$((n*2)); sips -z "$twice" "$twice" "$work/icon.png" --out "$work/VION.iconset/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$work/VION.iconset" -o Apps/macOS/Resources/VION.icns
