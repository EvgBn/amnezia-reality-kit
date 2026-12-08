# Phase 12 helpers: Web TG (Caddy → tproxy → teleproxy-web) live checks.
# shellcheck shell=bash

# web-tg-common: WEB_TG_UNIT_NAMES + carrier helpers (safe to re-source).
# shellcheck source=../../lib/web-tg-common.sh
source "${PREFLIGHT_DIR}/../lib/web-tg-common.sh"

preflight_check_web_tg_env() {
  if [[ "$(parse_bool "${ENABLE_WEB_TG:-}" 0)" != "1" ]]; then
    emit SKIP WEB_TG env "ENABLE_WEB_TG=0"
    return
  fi
  local miss=()
  [[ -n "${WEB_TG_HOSTNAME:-}" ]] || miss+=(WEB_TG_HOSTNAME)
  [[ -n "${WEB_TG_BIND_IP:-}" ]] || miss+=(WEB_TG_BIND_IP)
  [[ -n "${ACME_EMAIL:-}" ]] || miss+=(ACME_EMAIL)
  if [[ ${#miss[@]} -gt 0 ]]; then
    emit FAIL WEB_TG env "missing ${miss[*]}"
  else
    emit OK WEB_TG env "host=${WEB_TG_HOSTNAME} bind=${WEB_TG_BIND_IP}"
  fi
}

preflight_check_web_tg_units() {
  if [[ "$(parse_bool "${ENABLE_WEB_TG:-}" 0)" != "1" ]]; then
    return
  fi
  local u
  for u in "${WEB_TG_UNIT_NAMES[@]}"; do
    if systemctl is-active --quiet "${u}.service" 2>/dev/null; then
      emit OK WEB_TG "unit/${u}" "active"
    else
      emit FAIL WEB_TG "unit/${u}" "not active" "make web-tg-ensure"
    fi
  done
}

preflight_check_web_tg_listen() {
  if [[ "$(parse_bool "${ENABLE_WEB_TG:-}" 0)" != "1" ]]; then
    return
  fi
  local bind="${WEB_TG_BIND_IP:-}"
  local tport="${WEB_TG_TPROXY_PORT:-18080}"
  local bport="${WEB_TG_BACKEND_PORT:-2398}"
  if ss -lntp 2>/dev/null | grep -qE "127\\.0\\.0\\.1:${tport}\\b"; then
    emit OK WEB_TG "tcp/${tport}" "tproxy listen"
  else
    emit FAIL WEB_TG "tcp/${tport}" "tproxy not listening"
  fi
  if ss -lntp 2>/dev/null | grep -qE "127\\.0\\.0\\.1:${bport}\\b"; then
    emit OK WEB_TG "tcp/${bport}" "backend listen"
  else
    emit FAIL WEB_TG "tcp/${bport}" "backend not listening"
  fi
  if [[ -n "${bind}" ]] && ss -lntp 2>/dev/null | grep -qE "${bind}:443\\b|:443\\b"; then
    emit OK WEB_TG "tcp/443" "listener present"
  else
    emit WARN WEB_TG "tcp/443" "could not confirm bind ${bind}:443"
  fi
}

preflight_check_web_tg_http() {
  if [[ "$(parse_bool "${ENABLE_WEB_TG:-}" 0)" != "1" ]]; then
    return
  fi
  local host="${WEB_TG_HOSTNAME:-}"
  local bind="${WEB_TG_BIND_IP:-127.0.0.1}"
  [[ -n "${host}" ]] || return
  local code
  code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 15 \
    --resolve "${host}:443:${bind}" "https://${host}/" 2>/dev/null || echo 000)"
  if [[ "${code}" =~ ^[23] ]]; then
    emit OK WEB_TG https "https://${host}/ → HTTP ${code}"
  else
    emit FAIL WEB_TG https "https://${host}/ → HTTP ${code}" "check caddy/tproxy"
  fi
}

preflight_check_web_tg_carrier_mode() {
  if [[ "$(parse_bool "${ENABLE_WEB_TG:-}" 0)" != "1" ]]; then
    emit SKIP WEB_TG carrier "ENABLE_WEB_TG=0"
    return
  fi

  # WEB_TG_PROFILES is derived in web_tg_load_env; preflight_load_env may not set it.
  local profiles="${WEB_TG_PROFILES:-${DATA_DIR}/web-tg/profiles.json}"
  if [[ ! -f "${profiles}" ]]; then
    emit FAIL WEB_TG carrier "missing ${profiles}" "make web-tg-add NAME=default"
    return
  fi

  local out
  if ! out="$(web_tg_carrier_modes_summary "${profiles}")"; then
    emit FAIL WEB_TG carrier "${out#BAD }" \
      "valid: $(web_tg_carrier_modes_csv)"
    return
  fi

  local status="${out%% *}"
  local modes="${out#* }"
  # preflight_emit: CHECK_STRICT=1 / --strict promotes WARN→FAIL (CI gate).
  # WARN if any legacy https|https-lanes remains (mixed profiles included).
  if [[ "${status}" == "OK" ]]; then
    preflight_emit OK WEB_TG carrier "modes=${modes}"
  else
    preflight_emit WARN WEB_TG carrier "modes=${modes}" \
      "legacy https|https-lanes churn; make web-tg-carrier NAME=<name> MODE=websocket"
  fi
}
