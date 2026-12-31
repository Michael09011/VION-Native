#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" == Darwin ]]; then
  command -v brew >/dev/null || { echo "Install Homebrew manually first: https://brew.sh"; exit 1; }
  echo "Installing free build dependencies only; no sudo or full Xcode install."
  HOMEBREW_NO_AUTO_UPDATE=1 brew install mpv pkgconf
else
  echo "Install Swift 6, pkg-config, zlib development headers and python3 via trusted system packages."
fi
exec scripts/check-env.sh
