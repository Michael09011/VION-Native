#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift --version
if [[ "$(uname -s)" != Darwin ]]; then
  command -v pkg-config >/dev/null
  pkg-config --exists zlib
  echo "Linux core only. macOS app, player and Apple captions require native macOS."
  exit 0
fi
[[ "$(uname -m)" == arm64 ]] || { echo "ARM64 Mac required."; exit 1; }
sdk="$(xcrun --sdk macosx --show-sdk-version)"
echo "macOS SDK $sdk: $(xcrun --sdk macosx --show-sdk-path)"
[[ "${sdk%%.*}" -ge 26 ]] || { echo "macOS 26+ SDK required."; exit 1; }
command -v brew >/dev/null
command -v pkg-config >/dev/null
export PKG_CONFIG_PATH="$(brew --prefix mpv)/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
pkg-config --modversion mpv
command -v codesign >/dev/null
command -v hdiutil >/dev/null
