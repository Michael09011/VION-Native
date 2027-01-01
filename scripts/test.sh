#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/check-env.sh
fixture="$(mktemp -t vion-legacy.XXXXXX)"
trap 'rm -f "$fixture"' EXIT
python3 Tests/Fixtures/make_legacy.py "$fixture"
if [[ "$(uname -s)" == Darwin ]]; then
  source scripts/macos-pkgconfig.sh
fi
args=(--disable-xctest)
if [[ "$(uname -s)" == Darwin ]]; then
  macro="$(xcode-select -p)/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
  if [[ -f "$macro" ]]; then args+=(-Xswiftc -load-plugin-library -Xswiftc "$macro"); fi
fi
VION_LEGACY_FIXTURE="$fixture" swift test "${args[@]}" -j "${VION_JOBS:-2}"
