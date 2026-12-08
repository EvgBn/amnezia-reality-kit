#!/usr/bin/env bash
# Guard: Web TG make help stays truthful vs code (MODE/add/list/carrier/phase12).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
_LIB="$(cd "$(dirname "$0")/../lib" && pwd)"
# shellcheck source=../lib/assert.sh
source "${_LIB}/assert.sh"

HELP="$(cd "${REPO_ROOT}" && make help 2>/dev/null || true)"
[[ -n "${HELP}" ]] || fail "make help produced no output"

# Legend + dual typical + staging pin
echo "${HELP}" | grep -q 'https|https-lanes|websocket|websocket-lanes' \
  || fail "help missing carrier MODE legend CSV"
echo "${HELP}" | grep -q 'typical new:' || fail "help missing typical new"
echo "${HELP}" | grep -q 'typical existing:' || fail "help missing typical existing"
echo "${HELP}" | grep -q 'MODE=websocket' || fail "help missing MODE=websocket (existing/staging)"
echo "${HELP}" | grep -q 'staging:.*MODE=websocket' \
  || fail "help staging must pin MODE=websocket"
echo "${HELP}" | grep -q 'rollback:' || fail "help missing rollback"
echo "${HELP}" | grep -q 'NAME=<name>' || fail "help missing NAME=<name>"
echo "${HELP}" | grep -q 'web-tg-carrier' || fail "help missing web-tg-carrier"
echo "${HELP}" | grep -q 'carrier_mode' || fail "help should mention carrier_mode (phase 12)"
echo "${HELP}" | grep -qi 'ensure' || fail "help missing ensure"

# Targets mentioned in help exist in Makefile
for t in web-tg-list web-tg-add web-tg-carrier web-tg-rotate web-tg-remove web-tg-ensure verify-web-tg web-tg-smoke; do
  grep -qE "^${t}:" "${REPO_ROOT}/Makefile" || fail "Makefile missing target ${t}"
done

SET="${REPO_ROOT}/scripts/clients/web-tg/set-carrier-mode.sh"
ADD="${REPO_ROOT}/scripts/clients/web-tg/add-profile.sh"
LIST="${REPO_ROOT}/scripts/clients/web-tg/list.sh"
PHASE12="${REPO_ROOT}/scripts/preflight/phases/12-web-tg.sh"

[[ -x "${SET}" ]] || fail "set-carrier-mode.sh missing or not executable"
[[ -f "${ADD}" ]] || fail "missing add-profile.sh"
[[ -f "${LIST}" ]] || fail "missing list.sh"
grep -q 'preflight_check_web_tg_carrier_mode' "${PHASE12}" \
  || fail "phase 12 must call preflight_check_web_tg_carrier_mode"

grep -q 'WEB_TG_CARRIER_MODE' "${ADD}" || fail "add-profile must use WEB_TG_CARRIER_MODE"
grep -q 'MODE_EXPLICIT' "${ADD}" || fail "add-profile must support explicit MODE"
grep -q 'carrier_mode' "${ADD}" || fail "add-profile must write carrier_mode"
grep -q 'CARRIER' "${LIST}" || fail "list.sh must print CARRIER column"

# Light smoke: explicit websocket + preserve on re-add without mode
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT
ENV_FILE="${TMP}/empty.env"
: >"${ENV_FILE}"
DATA_DIR="${TMP}/data"
BUILD_DIR="${TMP}/build"
WEB_TG_DATA_DIR="${TMP}/web-tg"
WEB_TG_PROFILES="${WEB_TG_DATA_DIR}/profiles.json"
mkdir -p "${DATA_DIR}" "${BUILD_DIR}" "${WEB_TG_DATA_DIR}"
export ENV_FILE DATA_DIR BUILD_DIR WEB_TG_DATA_DIR WEB_TG_PROFILES
export ENABLE_WEB_TG=0
export WEB_TG_CARRIER_MODE=websocket
export WEB_TG_BACKEND_PORT=2398
chmod +x "${ADD}"

mode_of() {
  python3 - "${WEB_TG_PROFILES}" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))["profiles"][0]["carrier_mode"])
PY
}

"${ADD}" default websocket >/dev/null
[[ "$(mode_of)" == "websocket" ]] || fail "add explicit websocket want websocket"
"${ADD}" default >/dev/null
[[ "$(mode_of)" == "websocket" ]] || fail "re-add without MODE must preserve websocket"

echo "OK: test_web_tg_help"
