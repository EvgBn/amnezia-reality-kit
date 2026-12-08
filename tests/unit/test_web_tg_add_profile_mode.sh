#!/usr/bin/env bash
# Unit: add-profile / set-carrier-mode carrier_mode mutation (temp profiles).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
_LIB="$(cd "$(dirname "$0")/../lib" && pwd)"
# shellcheck source=../lib/assert.sh
source "${_LIB}/assert.sh"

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

ADD="${REPO_ROOT}/scripts/clients/web-tg/add-profile.sh"
SET="${REPO_ROOT}/scripts/clients/web-tg/set-carrier-mode.sh"
chmod +x "${ADD}" "${SET}"

mode_of() {
  python3 - "${WEB_TG_PROFILES}" <<'PY'
import json,sys
print(json.load(open(sys.argv[1]))["profiles"][0]["carrier_mode"])
PY
}
secret_of() {
  python3 - "${WEB_TG_PROFILES}" <<'PY'
import json,sys
print(json.load(open(sys.argv[1]))["profiles"][0]["secret"])
PY
}

# Isolate paths inside scripts via env; scripts source paths.sh then web_tg_load_env
# Override after load by exporting WEB_TG_* before invoke — scripts re-source ENV_FILE.
# Force WEB_TG_PROFILES by putting nothing in env file and exporting vars the load keeps:
# web_tg_load_env sets WEB_TG_PROFILES from WEB_TG_DATA_DIR if unset after env source.
# We export WEB_TG_PROFILES — but load does WEB_TG_PROFILES="${WEB_TG_PROFILES:-...}" so export works.

"${ADD}" default websocket >/dev/null
[[ "$(mode_of)" == "websocket" ]] || fail "add websocket"

sec1="$(secret_of)"
"${ADD}" default >/dev/null
[[ "$(mode_of)" == "websocket" ]] || fail "re-add without mode must preserve websocket"

"${ADD}" default https >/dev/null
[[ "$(mode_of)" == "https" ]] || fail "explicit https flip"
sec2="$(secret_of)"
# add-profile rotates secret on update (legacy behavior)
[[ "${sec1}" != "${sec2}" ]] || fail "add-profile should rotate secret on update"

"${SET}" default websocket >/dev/null
[[ "$(mode_of)" == "websocket" ]] || fail "set-carrier websocket"
sec3="$(secret_of)"
[[ "${sec2}" == "${sec3}" ]] || fail "set-carrier-mode must not change secret"

echo "OK: test_web_tg_add_profile_mode"
