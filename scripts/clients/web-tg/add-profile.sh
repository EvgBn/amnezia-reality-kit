#!/usr/bin/env bash
# Add or update a Web TG profile secret in .data/web-tg/profiles.json.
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
if [[ -z "${NAME}" || "${NAME}" == "-h" || "${NAME}" == "--help" ]]; then
  echo "Usage: $0 <name> [mode]" >&2
  echo "  Writes/updates profile in ${WEB_TG_PROFILES}" >&2
  echo "  mode: https|https-lanes|websocket|websocket-lanes (default: WEB_TG_CARRIER_MODE)" >&2
  exit 1
fi
validate_client_name "${NAME}"

MODE_EXPLICIT=0
if [[ -n "${2:-}" ]]; then
  MODE="$2"
  MODE_EXPLICIT=1
else
  MODE="${WEB_TG_CARRIER_MODE:-websocket}"
fi
web_tg_require_carrier_mode "${MODE}" || exit 1

mkdir -p "${WEB_TG_DATA_DIR}"
BACKEND="127.0.0.1:${WEB_TG_BACKEND_PORT}"
SECRET="$(web_tg_gen_secret)"
if [[ ! "${SECRET}" =~ ^[0-9a-f]{32}$ ]]; then
  log_error "secret generation failed"
  exit 1
fi

python3 - <<'PY' "${WEB_TG_PROFILES}" "${NAME}" "${SECRET}" "${BACKEND}" "${MODE}" "${MODE_EXPLICIT}"
import json, sys
from pathlib import Path

path = Path(sys.argv[1])
name, secret, backend, mode = sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
mode_explicit = sys.argv[6] == "1"
data = {"profiles": []}
if path.exists():
    data = json.loads(path.read_text() or '{"profiles":[]}')
profiles = data.setdefault("profiles", [])
updated = False
for p in profiles:
    if p.get("name") == name:
        p["secret"] = secret
        p["backend"] = backend
        if mode_explicit:
            p["carrier_mode"] = mode
        else:
            p.setdefault("carrier_mode", mode)
        updated = True
        break
if not updated:
    profiles.append({
        "name": name,
        "secret": secret,
        "backend": backend,
        "carrier_mode": mode,
    })
path.write_text(json.dumps(data, indent=2) + "\n")
carrier = next(p.get("carrier_mode", mode) for p in profiles if p.get("name") == name)
print(f"[web-tg-add] {'updated' if updated else 'added'} name={name} mode={carrier}")
print(f"[web-tg-add] secret={secret}")
print("\033[1;31m[web-tg-add] REQUIRED: make web-tg-ensure\033[0m")
print("\033[1;31m[web-tg-add] Without ensure the new secret is NOT live on the host.\033[0m")
PY
chmod 600 "${WEB_TG_PROFILES}"
