#!/usr/bin/env bash
# Focused unit: shared carrier_mode validation (no full web-tg render).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
_LIB="$(cd "$(dirname "$0")/../lib" && pwd)"
# shellcheck source=../lib/assert.sh
source "${_LIB}/assert.sh"
# shellcheck source=../../scripts/lib/paths.sh
source "${REPO_ROOT}/scripts/lib/paths.sh"
# shellcheck source=../../scripts/lib/common.sh
source "${REPO_ROOT}/scripts/lib/common.sh"
# shellcheck source=../../scripts/lib/web-tg-common.sh
source "${REPO_ROOT}/scripts/lib/web-tg-common.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

cat >"${TMP}/ok.json" <<'JSON'
{"profiles":[{"name":"default","secret":"aa","backend":"127.0.0.1:2398","carrier_mode":"websocket"}]}
JSON
web_tg_validate_carrier_profiles_file "${TMP}/ok.json" || fail "websocket should validate"
out="$(web_tg_carrier_modes_summary "${TMP}/ok.json")"
[[ "${out}" == "OK websocket" ]] || fail "want OK websocket got ${out}"

cat >"${TMP}/legacy.json" <<'JSON'
{"profiles":[
  {"name":"a","secret":"aa","backend":"127.0.0.1:2398","carrier_mode":"https"},
  {"name":"b","secret":"bb","backend":"127.0.0.1:2398","carrier_mode":"websocket"}
]}
JSON
out="$(web_tg_carrier_modes_summary "${TMP}/legacy.json")"
[[ "${out}" == "LEGACY https,websocket" ]] || fail "want LEGACY https,websocket got ${out}"

cat >"${TMP}/bad.json" <<'JSON'
{"profiles":[{"name":"default","secret":"aa","backend":"127.0.0.1:2398","carrier_mode":"nope"}]}
JSON
if web_tg_validate_carrier_profiles_file "${TMP}/bad.json" 2>/dev/null; then
  fail "invalid mode must fail"
fi

ex="${REPO_ROOT}/config/web-tg/profiles.example.json"
python3 - "${ex}" <<'PY'
import json,sys
m=json.load(open(sys.argv[1]))["profiles"][0].get("carrier_mode")
assert m=="websocket", m
PY

grep -q 'web_tg_validate_carrier_profiles_file' "${REPO_ROOT}/scripts/setup/web-tg/render.sh" \
  || fail "render.sh must call web_tg_validate_carrier_profiles_file"

echo "OK: test_web_tg_render_carrier_validate"
