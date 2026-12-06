#!/usr/bin/env bash
# Rotate secret for an existing Web TG profile only (refuses unknown names).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../../lib/paths.sh
source "${SCRIPT_DIR}/../../lib/paths.sh"
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"
# shellcheck source=../../lib/web-tg-common.sh
source "${SCRIPT_DIR}/../../lib/web-tg-common.sh"

web_tg_load_env

NAME="${1:-}"
if [[ -z "${NAME}" || "${NAME}" == "-h" || "${NAME}" == "--help" ]]; then
  echo "Usage: $0 <name>" >&2
  exit 1
fi

if [[ ! -f "${WEB_TG_PROFILES}" ]]; then
  echo "[web-tg-rotate] no profiles file: ${WEB_TG_PROFILES}" >&2
  echo "  Create: make web-tg-add NAME=${NAME}" >&2
  exit 1
fi

if ! python3 -c \
  'import json,sys; p=json.load(open(sys.argv[1])); sys.exit(0 if any(x.get("name")==sys.argv[2] for x in (p.get("profiles") or [])) else 1)' \
  "${WEB_TG_PROFILES}" "${NAME}"; then
  echo "[web-tg-rotate] unknown profile: ${NAME}" >&2
  echo "  Create: make web-tg-add NAME=${NAME}" >&2
  exit 1
fi

exec "${SCRIPT_DIR}/add-profile.sh" "${NAME}"
