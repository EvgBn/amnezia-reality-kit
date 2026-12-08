#!/usr/bin/env bash
# Render Web TG configs from templates + .data/.env + profiles.json
# → .data/build/web-tg/
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../../lib/paths.sh
source "${SCRIPT_DIR}/../../lib/paths.sh"
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"
# shellcheck source=../../lib/web-tg-common.sh
source "${SCRIPT_DIR}/../../lib/web-tg-common.sh"

web_tg_load_env

if [[ "${ENABLE_WEB_TG}" != "1" ]]; then
  echo "[web-tg-render] ENABLE_WEB_TG=0 — skip"
  exit 0
fi

TMPL_DIR="${REPO_ROOT}/config/web-tg"
SYSTEMD_TMPL="${REPO_ROOT}/config/web-tg/systemd"
WEB_TG_OUT="${WEB_TG_BUILD_DIR}"
mkdir -p "${WEB_TG_OUT}" "${WEB_TG_OUT}/systemd" "${WEB_TG_OUT}/systemd/caddy.service.d" \
 

require_var() {
  local n="$1"
  if [[ -z "${!n:-}" ]]; then
    log_error "web-tg: ${n} is required when ENABLE_WEB_TG=1"
    exit 1
  fi
}

require_var WEB_TG_HOSTNAME
require_var WEB_TG_BIND_IP
require_var ACME_EMAIL
require_var SOCKS_PASSWORD

if [[ -z "${WEB_TG_NAT_INFO}" ]]; then
  # Default: loopback mapped to first IPv4 in IN_INGRESS
  local_ip="$(IN_INGRESS="${IN_INGRESS:-}" python3 -c 'import os,re; m=re.findall(r"\b\d+\.\d+\.\d+\.\d+\b", os.environ.get("IN_INGRESS","")); print(m[0] if m else "")')"
  if [[ -n "${local_ip}" ]]; then
    WEB_TG_NAT_INFO="127.0.0.1:${local_ip}"
  else
    log_error "web-tg: set WEB_TG_NAT_INFO (e.g. 127.0.0.1:45.66.13.86)"
    exit 1
  fi
fi

if [[ ! -f "${WEB_TG_PROFILES}" ]]; then
  log_error "missing ${WEB_TG_PROFILES} — make web-tg-add NAME=default"
  exit 1
fi

if [[ ! -f "${WEB_TG_TOKEN_KEY}" ]]; then
  mkdir -p "$(dirname "${WEB_TG_TOKEN_KEY}")"
  openssl rand -out "${WEB_TG_TOKEN_KEY}" 32
  chmod 600 "${WEB_TG_TOKEN_KEY}"
  echo "[web-tg-render] generated token.key"
fi

export WEB_TG_HOSTNAME WEB_TG_BIND_IP WEB_TG_SITE_ROOT \
  WEB_TG_TPROXY_PORT WEB_TG_ADMIN_PORT WEB_TG_BACKEND_PORT \
  WEB_TG_BACKEND_STATS_PORT WEB_TG_NAT_INFO ACME_EMAIL \
  TELEPROXY_VERSION SOCKS_USER SOCKS_PASSWORD SOCKS_PORT

# Caddyfile: only substitute bind/port — leave {$TPROXY_HOSTNAME}/{$ACME_EMAIL} for Caddy runtime
envsubst '${WEB_TG_BIND_IP} ${WEB_TG_TPROXY_PORT}' \
  < "${TMPL_DIR}/Caddyfile.tmpl" > "${WEB_TG_OUT}/Caddyfile.kit"

envsubst '${WEB_TG_HOSTNAME} ${WEB_TG_TPROXY_PORT} ${WEB_TG_ADMIN_PORT} ${WEB_TG_SITE_ROOT}' \
  < "${TMPL_DIR}/tproxy-config.json.tmpl" > "${WEB_TG_OUT}/config.json"

# Validate JSON
python3 -c "import json,sys; json.load(open(sys.argv[1]))" "${WEB_TG_OUT}/config.json"

envsubst '${WEB_TG_BACKEND_PORT}' \
  < "${TMPL_DIR}/tproxy-firewall.nft.tmpl" > "${WEB_TG_OUT}/firewall.nft"

# Site snapshot into build (install must rsync from WEB_TG_OUT, not config/ directly).
# Hostname SSOT: WEB_TG_HOSTNAME → envsubst into html/robots/sitemap.
rm -rf "${WEB_TG_OUT}/site"
mkdir -p "${WEB_TG_OUT}/site"
rsync -a "${TMPL_DIR}/site/" "${WEB_TG_OUT}/site/"
export WEB_TG_HOSTNAME
while IFS= read -r -d '' site_f; do
  tmp="$(mktemp)"
  # mktemp is 0600; tproxy/caddy must read public site files
  envsubst '${WEB_TG_HOSTNAME}' < "${site_f}" > "${tmp}"
  chmod 0644 "${tmp}"
  mv "${tmp}" "${site_f}"
done < <(find "${WEB_TG_OUT}/site" -type f \( -name '*.html' -o -name 'robots.txt' -o -name 'sitemap.xml' \) -print0)
# Fail render on invalid carrier_mode (do not copy silently).
web_tg_validate_carrier_profiles_file "${WEB_TG_PROFILES}"
cp "${WEB_TG_PROFILES}" "${WEB_TG_OUT}/profiles.json"
cp "${WEB_TG_TOKEN_KEY}" "${WEB_TG_OUT}/token.key"
chmod 600 "${WEB_TG_OUT}/profiles.json" "${WEB_TG_OUT}/token.key"

# teleproxy toml + [[secret]] from profiles
envsubst '${WEB_TG_BACKEND_PORT} ${WEB_TG_BACKEND_STATS_PORT} ${SOCKS_USER} ${SOCKS_PASSWORD} ${SOCKS_PORT}' \
  < "${TMPL_DIR}/teleproxy-web.toml.tmpl" > "${WEB_TG_OUT}/config.toml"
python3 - <<'PY' "${WEB_TG_PROFILES}" "${WEB_TG_OUT}/config.toml"
import json, sys
from pathlib import Path
profiles = json.loads(Path(sys.argv[1]).read_text())
toml_path = Path(sys.argv[2])
body = toml_path.read_text().rstrip() + "\n"
for p in profiles.get("profiles") or []:
    secret = p.get("secret") or ""
    if not secret:
        raise SystemExit(f"profile {p.get('name')!r} missing secret")
    body += f'\n[[secret]]\nkey = "{secret}"\n'
toml_path.write_text(body)
PY
chmod 640 "${WEB_TG_OUT}/config.toml"

# systemd units from WEB_TG_UNIT_NAMES (+ caddy drop-in special-case)
for u in "${WEB_TG_UNIT_NAMES[@]}"; do
  if [[ -f "${SYSTEMD_TMPL}/${u}.service.tmpl" ]]; then
    case "${u}" in
      web-tg-backend)
        envsubst '${TELEPROXY_VERSION} ${WEB_TG_NAT_INFO}' \
          < "${SYSTEMD_TMPL}/${u}.service.tmpl" \
          > "${WEB_TG_OUT}/systemd/${u}.service"
        ;;
      *)
        log_error "web-tg-render: no envsubst mapping for ${u}.service.tmpl"
        exit 1
        ;;
    esac
  elif [[ -f "${SYSTEMD_TMPL}/${u}.service" ]]; then
    cp "${SYSTEMD_TMPL}/${u}.service" "${WEB_TG_OUT}/systemd/${u}.service"
  else
    log_error "web-tg-render: missing systemd template for ${u}"
    exit 1
  fi
done
envsubst '${WEB_TG_HOSTNAME} ${WEB_TG_SITE_ROOT} ${ACME_EMAIL}' \
  < "${SYSTEMD_TMPL}/caddy.service.d/20-kit.conf.tmpl" \
  > "${WEB_TG_OUT}/systemd/caddy.service.d/20-kit.conf"

# hostname marker (site already envsubst'd into WEB_TG_OUT/site/)
printf '%s\n' "${WEB_TG_HOSTNAME}" > "${WEB_TG_OUT}/HOSTNAME"

echo "[web-tg-render] OK → ${WEB_TG_OUT}"
