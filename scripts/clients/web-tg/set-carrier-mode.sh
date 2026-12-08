#!/usr/bin/env bash
# Set carrier_mode on an existing Web TG profile (profiles.json only).
set -euo pipefail
umask 077

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../../lib/paths.sh
source "${SCRIPT_DIR}/../../lib/paths.sh"
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"
# shellcheck source=../../lib/web-tg-common.sh
source "${SCRIPT_DIR}/../../lib/web-tg-common.sh"

web_tg_load_env

NAME="${1:-}"
MODE="${2:-}"
if [[ -z "${NAME}" || -z "${MODE}" || "${NAME}" == "-h" || "${NAME}" == "--help" ]]; then
  echo "Usage: $0 <name> <mode>" >&2
  echo "  mode: https|https-lanes|websocket|websocket-lanes" >&2
  exit 1
fi
validate_client_name "${NAME}"
web_tg_require_carrier_mode "${MODE}" || exit 1

if [[ ! -f "${WEB_TG_PROFILES}" ]]; then
  log_error "missing ${WEB_TG_PROFILES} — make web-tg-add NAME=${NAME}"
  exit 2
fi

set +e
python3 - <<'PY' "${WEB_TG_PROFILES}" "${NAME}" "${MODE}"
import json, sys
from pathlib import Path

path = Path(sys.argv[1])
name, mode = sys.argv[2], sys.argv[3]
data = json.loads(path.read_text())
profiles = data.get("profiles") or []
found = False
for p in profiles:
    if p.get("name") == name:
        p["carrier_mode"] = mode
        found = True
        break
if not found:
    raise SystemExit(2)
path.write_text(json.dumps(data, indent=2) + "\n")
print(f"[web-tg-carrier] name={name} mode={mode}")
PY
rc=$?
set -e
if [[ "${rc}" -eq 2 ]]; then
  log_error "profile not found: ${NAME}"
  exit 2
elif [[ "${rc}" -ne 0 ]]; then
  exit "${rc}"
fi
chmod 600 "${WEB_TG_PROFILES}"
echo -e "\033[1;31m[web-tg-carrier] REQUIRED: make web-tg-ensure\033[0m"
