#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo "Native build requires user's ARM64 Mac."; exit 1; }
scripts/check-env.sh
export PKG_CONFIG_PATH="$(brew --prefix mpv)/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
swift build --arch arm64 -c release --product VIONNative -j "${VION_JOBS:-2}" -Xlinker -headerpad_max_install_names
