#!/usr/bin/env bash
# Shared paths/env for Web TG (Caddy → tproxy → teleproxy-web).
# shellcheck shell=bash

# shellcheck source=web-tg-units.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/web-tg-units.sh"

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

  WEB_TG_DATA_DIR="${WEB_TG_DATA_DIR:-${DATA_DIR}/web-tg}"
  WEB_TG_PROFILES="${WEB_TG_PROFILES:-${WEB_TG_DATA_DIR}/profiles.json}"
  WEB_TG_TOKEN_KEY="${WEB_TG_TOKEN_KEY:-${WEB_TG_DATA_DIR}/token.key}"
  WEB_TG_BUILD_DIR="${WEB_TG_BUILD_DIR:-${BUILD_DIR}/web-tg}"
}

web_tg_gen_secret() {
  openssl rand -hex 16
}
