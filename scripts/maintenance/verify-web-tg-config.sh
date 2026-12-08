#!/usr/bin/env bash
# Architectural gates for Web TG render output / templates.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../lib/paths.sh
source "${SCRIPT_DIR}/../lib/paths.sh"
# shellcheck source=../lib/common.sh
source "${SCRIPT_DIR}/../lib/common.sh"
# shellcheck source=../lib/web-tg-common.sh
source "${SCRIPT_DIR}/../lib/web-tg-common.sh"

web_tg_load_env
fail=0

ok()  { echo "OK   $1"; }
bad() { echo "FAIL $1"; fail=1; }

[[ -f "${REPO_ROOT}/config/web-tg/Caddyfile.tmpl" ]] && ok "Caddyfile.tmpl present" || bad "Caddyfile.tmpl present"
[[ -f "${REPO_ROOT}/config/web-tg/tproxy-config.json.tmpl" ]] && ok "tproxy-config.json.tmpl present" || bad "tproxy-config.json.tmpl present"
[[ -f "${REPO_ROOT}/config/web-tg/systemd/tproxy-server.service" ]] && ok "tproxy-server.service present" || bad "tproxy-server.service present"

if [[ "${ENABLE_WEB_TG}" == "1" ]]; then
  if [[ -f "${WEB_TG_BUILD_DIR}/Caddyfile.kit" ]]; then
    if grep -q ':8443' "${WEB_TG_BUILD_DIR}/Caddyfile.kit"; then
      bad "Caddyfile must not contain forensic :8443"
    else
      ok "Caddyfile has no forensic :8443"
    fi
    if grep -qF "bind ${WEB_TG_BIND_IP}" "${WEB_TG_BUILD_DIR}/Caddyfile.kit"; then
      ok "Caddyfile bind IP rendered"
    else
      bad "Caddyfile missing bind ${WEB_TG_BIND_IP}"
    fi
  else
    echo "SKIP build output (run render first)"
  fi

  if [[ -d "${WEB_TG_BUILD_DIR}/site" && -n "${WEB_TG_HOSTNAME}" ]]; then
    if grep -RIn --exclude='*.svg' --exclude='*.css' --exclude='*.ico' \
        -F '${WEB_TG_HOSTNAME}' "${WEB_TG_BUILD_DIR}/site" >/dev/null 2>&1; then
      bad "site still has unsubst ${WEB_TG_HOSTNAME} (re-run render)"
    elif grep -RIn --exclude='*.svg' --exclude='*.css' --exclude='*.ico' \
        -F "${WEB_TG_HOSTNAME}" "${WEB_TG_BUILD_DIR}/site" >/dev/null 2>&1; then
      ok "site hostname rendered (${WEB_TG_HOSTNAME})"
    else
      bad "site missing rendered hostname ${WEB_TG_HOSTNAME}"
    fi
  fi

  [[ -f "${WEB_TG_PROFILES}" ]] && ok "profiles.json in .data" || bad "profiles.json missing"

  if [[ -f "${WEB_TG_PROFILES}" ]]; then
    if web_tg_validate_carrier_profiles_file "${WEB_TG_PROFILES}"; then
      ok "profiles.json carrier_mode valid"
    else
      bad "profiles.json carrier_mode invalid"
    fi
  fi

  if [[ -f "${WEB_TG_BUILD_DIR}/profiles.json" ]]; then
    if web_tg_validate_carrier_profiles_file "${WEB_TG_BUILD_DIR}/profiles.json"; then
      ok "build profiles.json carrier_mode preserved"
    else
      bad "build profiles.json carrier_mode invalid"
    fi
  fi

  caddy_check=""
  if [[ -f "${WEB_TG_BUILD_DIR}/Caddyfile.kit" ]]; then
    caddy_check="${WEB_TG_BUILD_DIR}/Caddyfile.kit"
  elif [[ -f "${REPO_ROOT}/config/web-tg/Caddyfile.tmpl" ]]; then
    caddy_check="${REPO_ROOT}/config/web-tg/Caddyfile.tmpl"
  fi
  if [[ -n "${caddy_check}" ]]; then
    if grep -qE -- '-Upgrade|-Connection' "${caddy_check}"; then
      bad "Caddyfile strips Upgrade/Connection (breaks websocket)"
    else
      ok "Caddyfile does not strip Upgrade/Connection"
    fi
  fi
else
  echo "SKIP ENABLE_WEB_TG=0"
fi

exit "${fail}"
