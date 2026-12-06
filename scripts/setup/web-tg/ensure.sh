#!/usr/bin/env bash
# Render + install + restart Web TG stack (idempotent).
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
  echo "[web-tg-ensure] ENABLE_WEB_TG=0 — skip"
  exit 0
fi

# Elevate once, then render+install+restart (avoids double render).
if [[ "${EUID}" -ne 0 ]]; then
  exec sudo "${SCRIPT_DIR}/ensure.sh"
fi

web_tg_load_env
"${SCRIPT_DIR}/render.sh"
"${SCRIPT_DIR}/install-host.sh"

u=
for u in "${WEB_TG_UNIT_NAMES[@]}"; do
  systemctl restart "${u}.service"
done
for u in "${WEB_TG_UNIT_NAMES[@]}"; do
  systemctl is-active --quiet "${u}.service"
done
echo "[web-tg-ensure] active: ${WEB_TG_UNIT_NAMES[*]}"
