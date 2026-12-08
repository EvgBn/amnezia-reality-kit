#!/usr/bin/env bash
# Shared paths/env for Web TG (Caddy → tproxy → teleproxy-web).
# shellcheck shell=bash

# shellcheck source=web-tg-units.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/web-tg-units.sh"

# Shared allowlist SSOT — web_tg_carrier_modes_csv is canonical; require + summary consume it.
web_tg_carrier_modes_csv() {
  printf '%s' "https,https-lanes,websocket,websocket-lanes"
}

web_tg_require_carrier_mode() {
  local mode="$1" m
  local -a modes=()
  IFS=',' read -r -a modes <<< "$(web_tg_carrier_modes_csv)"
  for m in "${modes[@]}"; do
    [[ "${mode}" == "${m}" ]] && return 0
  done
  log_error "web-tg: invalid carrier_mode='${mode}' (want $(web_tg_carrier_modes_csv))"
  return 1
}

# Print "OK modes..." or "LEGACY modes..." or "BAD ..." (exit 1).
# Missing carrier_mode → https. LEGACY = any https|https-lanes still present.
web_tg_carrier_modes_summary() {
  local file="$1"
  python3 - "${file}" "$(web_tg_carrier_modes_csv)" <<'PY'
import json, sys
valid = set(sys.argv[2].split(","))
legacy = {"https", "https-lanes"}
data = json.load(open(sys.argv[1]))
bad, modes = [], []
legacy_hit = False
for p in data.get("profiles", []):
    name = p.get("name", "?")
    mode = p.get("carrier_mode", "https")
    modes.append(mode)
    if mode not in valid:
        bad.append(f"{name}={mode}")
    if mode in legacy:
        legacy_hit = True
if bad:
    print("BAD " + ",".join(bad))
    raise SystemExit(1)
status = "LEGACY" if legacy_hit else "OK"
print(f"{status} " + ",".join(modes))
PY
}

web_tg_validate_carrier_profiles_file() {
  local file="$1"
  web_tg_carrier_modes_summary "${file}" >/dev/null
}

web_tg_load_env() {
  if [[ -f "${ENV_FILE}" ]]; then
    set -a
    # shellcheck disable=SC1090
    source "${ENV_FILE}"
    set +a
  fi
  ENABLE_WEB_TG="$(parse_bool "${ENABLE_WEB_TG:-}" 0)"
  WEB_TG_HOSTNAME="${WEB_TG_HOSTNAME:-}"
  WEB_TG_BIND_IP="${WEB_TG_BIND_IP:-}"
  WEB_TG_SITE_ROOT="${WEB_TG_SITE_ROOT:-/srv/tproxy-site}"
  WEB_TG_TPROXY_PORT="${WEB_TG_TPROXY_PORT:-18080}"
  WEB_TG_ADMIN_PORT="${WEB_TG_ADMIN_PORT:-8081}"
  WEB_TG_BACKEND_PORT="${WEB_TG_BACKEND_PORT:-2398}"
  WEB_TG_BACKEND_STATS_PORT="${WEB_TG_BACKEND_STATS_PORT:-2399}"
  WEB_TG_NAT_INFO="${WEB_TG_NAT_INFO:-}"
  ACME_EMAIL="${ACME_EMAIL:-}"
  TELEPROXY_VERSION="${TELEPROXY_VERSION:-4.12.0}"
  SOCKS_USER="${SOCKS_USER:-vpn-user}"
  SOCKS_PASSWORD="${SOCKS_PASSWORD:-}"
  SOCKS_PORT="${SOCKS_PORT:-1080}"

  # empty WEB_TG_CARRIER_MODE= in .env must not stick; default websocket
  WEB_TG_CARRIER_MODE="${WEB_TG_CARRIER_MODE:-}"
  [[ -n "${WEB_TG_CARRIER_MODE}" ]] || WEB_TG_CARRIER_MODE=websocket
  web_tg_require_carrier_mode "${WEB_TG_CARRIER_MODE}" || return 1

  WEB_TG_DATA_DIR="${WEB_TG_DATA_DIR:-${DATA_DIR}/web-tg}"
  WEB_TG_PROFILES="${WEB_TG_PROFILES:-${WEB_TG_DATA_DIR}/profiles.json}"
  WEB_TG_TOKEN_KEY="${WEB_TG_TOKEN_KEY:-${WEB_TG_DATA_DIR}/token.key}"
  WEB_TG_BUILD_DIR="${WEB_TG_BUILD_DIR:-${BUILD_DIR}/web-tg}"
}

web_tg_gen_secret() {
  openssl rand -hex 16
}
