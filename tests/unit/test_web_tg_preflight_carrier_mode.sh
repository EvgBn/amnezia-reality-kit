#!/usr/bin/env bash
# Unit tests for Web TG carrier_mode preflight (phase 12).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
_LIB="$(cd "$(dirname "$0")/../lib" && pwd)"
# shellcheck source=../lib/preflight.sh
source "${_LIB}/preflight.sh"
# shellcheck source=../../scripts/lib/paths.sh
source "${REPO_ROOT}/scripts/lib/paths.sh"
# shellcheck source=../../scripts/lib/common.sh
source "${REPO_ROOT}/scripts/lib/common.sh"
# shellcheck source=../../scripts/preflight/lib/emit.sh
source "${REPO_ROOT}/scripts/preflight/lib/emit.sh"
preflight_test_bootstrap

export PREFLIGHT_DIR="${REPO_ROOT}/scripts/preflight"
# shellcheck source=../../scripts/preflight/lib/web-tg.sh
source "${REPO_ROOT}/scripts/preflight/lib/web-tg.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

write_profiles() {
  local mode="$1"
  cat >"${TMP}/profiles.json" <<INNER
{
  "profiles": [
    {
      "name": "default",
      "secret": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      "backend": "127.0.0.1:2398",
      "carrier_mode": "${mode}"
    }
  ]
}
INNER
}

run_carrier() {
  preflight_check_web_tg_carrier_mode
}

ENABLE_WEB_TG=0
WEB_TG_PROFILES="${TMP}/profiles.json"
preflight_expect_skips 1 "disabled skips" run_carrier

ENABLE_WEB_TG=1
WEB_TG_PROFILES="${TMP}/missing.json"
preflight_expect_fails 1 "missing profiles fails" run_carrier

write_profiles "https"
WEB_TG_PROFILES="${TMP}/profiles.json"
PREFLIGHT_STRICT=0
preflight_expect_warns 1 "https warns" run_carrier
preflight_capture_has WARN carrier "modes=https" || fail "expected carrier WARN for https"

write_profiles "websocket"
preflight_expect_capture "websocket ok" run_carrier
preflight_capture_has OK carrier "modes=websocket" || fail "expected carrier OK for websocket"

cat >"${TMP}/profiles.json" <<'MIX'
{
  "profiles": [
    {"name":"a","secret":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","backend":"127.0.0.1:2398","carrier_mode":"https"},
    {"name":"b","secret":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","backend":"127.0.0.1:2398","carrier_mode":"websocket"}
  ]
}
MIX
preflight_expect_warns 1 "mixed legacy warns" run_carrier
preflight_capture_has WARN carrier "modes=https,websocket" || fail "expected WARN for mixed"

write_profiles "bogus"
preflight_expect_fails 1 "invalid mode fails" run_carrier
preflight_capture_has FAIL carrier "default=bogus" || fail "expected FAIL detail for bogus mode"

write_profiles "https"
PREFLIGHT_STRICT=1
preflight_expect_fails 1 "strict https fails" run_carrier
preflight_capture_has FAIL carrier "modes=https" || fail "expected STRICT FAIL for https"
PREFLIGHT_STRICT=0

echo "OK: test_web_tg_preflight_carrier_mode"
