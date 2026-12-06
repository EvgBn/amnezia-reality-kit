#!/usr/bin/env bash
# Install rendered Web TG artifacts to host paths + systemd (root).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../../lib/paths.sh
source "${SCRIPT_DIR}/../../lib/paths.sh"
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"
# shellcheck source=../../lib/web-tg-common.sh
source "${SCRIPT_DIR}/../../lib/web-tg-common.sh"

if [[ "${EUID}" -ne 0 ]]; then
  log_error "Run as root: sudo $0"
  exit 1
fi

web_tg_load_env
if [[ "${ENABLE_WEB_TG}" != "1" ]]; then
  echo "[web-tg-install] ENABLE_WEB_TG=0 — skip"
  exit 0
fi

WEB_TG_OUT="${WEB_TG_BUILD_DIR}"
if [[ ! -f "${WEB_TG_OUT}/Caddyfile.kit" || ! -f "${WEB_TG_OUT}/config.json" || ! -d "${WEB_TG_OUT}/site" ]]; then
  log_error "missing render output in ${WEB_TG_OUT} — run scripts/setup/web-tg/render.sh first"
  exit 1
fi

for bin in caddy tproxy-server; do
  if [[ ! -x "/usr/local/bin/${bin}" ]]; then
    log_error "missing /usr/local/bin/${bin} — install binary before web-tg-install"
    exit 1
  fi
done

install -d -m 0755 /etc/caddy /etc/tproxy-server /etc/web-tg-backend \
  /etc/systemd/system/caddy.service.d \
  "${WEB_TG_SITE_ROOT}"

# users
id caddy >/dev/null 2>&1 || useradd --system --home /var/lib/caddy --shell /usr/sbin/nologin caddy
id tproxy >/dev/null 2>&1 || useradd --system --home /nonexistent --shell /usr/sbin/nologin tproxy
getent group mtproxy >/dev/null 2>&1 || groupadd --system mtproxy

install -m 0644 "${WEB_TG_OUT}/Caddyfile.kit" /etc/caddy/Caddyfile.kit
install -m 0640 -o root -g tproxy "${WEB_TG_OUT}/config.json" /etc/tproxy-server/config.json
install -m 0644 "${WEB_TG_OUT}/firewall.nft" /etc/tproxy-server/firewall.nft
install -m 0400 -o root -g root "${WEB_TG_OUT}/profiles.json" /etc/tproxy-server/profiles.json
install -m 0400 -o tproxy -g tproxy "${WEB_TG_OUT}/token.key" /etc/tproxy-server/token.key
install -m 0640 -o root -g mtproxy "${WEB_TG_OUT}/config.toml" /etc/web-tg-backend/config.toml

# Unit files from WEB_TG_UNIT_NAMES SSOT (+ caddy drop-in special-case).
for u in "${WEB_TG_UNIT_NAMES[@]}"; do
  install -m 0644 "${WEB_TG_OUT}/systemd/${u}.service" "/etc/systemd/system/${u}.service"
done
install -m 0644 "${WEB_TG_OUT}/systemd/caddy.service.d/20-kit.conf" \
  /etc/systemd/system/caddy.service.d/20-kit.conf

# Legacy cutover drop-in (stock mtproxy Wants wipe) — remove if present
rm -f /etc/systemd/system/tproxy-server.service.d/backend.conf
rmdir /etc/systemd/system/tproxy-server.service.d 2>/dev/null || true
# Legacy names from pre-web-tg / mtproxy-web-backend era
if systemctl list-unit-files mtproxy-web-backend.service >/dev/null 2>&1; then
  systemctl disable --now mtproxy-web-backend.service 2>/dev/null || true
  rm -f /etc/systemd/system/mtproxy-web-backend.service
fi
docker rm -f mtproxy-web-backend 2>/dev/null || true
if [[ -d /etc/mtproxy-web-backend && ! -e /etc/web-tg-backend/config.toml ]]; then
  mkdir -p /etc/web-tg-backend
  cp -a /etc/mtproxy-web-backend/config.toml /etc/web-tg-backend/config.toml 2>/dev/null || true
fi

rsync -a --delete "${WEB_TG_OUT}/site/" "${WEB_TG_SITE_ROOT}/"
chown -R root:root "${WEB_TG_SITE_ROOT}"
# Public decoy site must be readable by tproxy/caddy (User=tproxy / caddy)
find "${WEB_TG_SITE_ROOT}" -type d -exec chmod 0755 {} +
find "${WEB_TG_SITE_ROOT}" -type f -exec chmod 0644 {} +

systemctl daemon-reload
enable_args=()
for u in "${WEB_TG_UNIT_NAMES[@]}"; do
  enable_args+=("${u}.service")
done
systemctl enable "${enable_args[@]}"

echo "[web-tg-install] OK (units enabled; start via ensure)"
