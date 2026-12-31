#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/check-env.sh
fixture="$(mktemp -t vion-legacy.XXXXXX)"
trap 'rm -f "$fixture"' EXIT
python3 Tests/Fixtures/make_legacy.py "$fixture"
if [[ "$(uname -s)" == Darwin ]]; then
  export PKG_CONFIG_PATH="$(brew --prefix mpv)/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
fi
VION_LEGACY_FIXTURE="$fixture" swift test -j "${VION_JOBS:-2}"
