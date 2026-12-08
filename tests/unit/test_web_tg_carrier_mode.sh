#!/usr/bin/env bash
# Unit: WEB_TG_CARRIER_MODE via web_tg_load_env.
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
# Isolate from live .data/.env
ENV_FILE="${TMP}/empty.env"
: >"${ENV_FILE}"
DATA_DIR="${TMP}/data"
BUILD_DIR="${TMP}/build"
mkdir -p "${DATA_DIR}" "${BUILD_DIR}"

unset WEB_TG_CARRIER_MODE || true
web_tg_load_env
[[ "${WEB_TG_CARRIER_MODE}" == "websocket" ]] || fail "default carrier_mode want websocket got ${WEB_TG_CARRIER_MODE}"

WEB_TG_CARRIER_MODE=websocket
web_tg_load_env
[[ "${WEB_TG_CARRIER_MODE}" == "websocket" ]] || fail "explicit websocket"

WEB_TG_CARRIER_MODE=https
web_tg_load_env
[[ "${WEB_TG_CARRIER_MODE}" == "https" ]] || fail "explicit https"

WEB_TG_CARRIER_MODE=bogus
if web_tg_load_env 2>/dev/null; then
  fail "invalid WEB_TG_CARRIER_MODE should fail"
fi

echo "OK: test_web_tg_carrier_mode"
