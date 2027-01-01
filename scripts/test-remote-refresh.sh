#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
portfile="$(mktemp -t vion-refresh-server.XXXXXX)"
python3 Tests/Fixtures/refresh_server.py "$portfile" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; rm -f "$portfile"' EXIT
for i in {1..50}; do [[ -s "$portfile" ]] && break; sleep .1; done
[[ -s "$portfile" ]]
VION_TEST_REFRESH_URL="http://127.0.0.1:$(cat "$portfile")" scripts/test.sh
