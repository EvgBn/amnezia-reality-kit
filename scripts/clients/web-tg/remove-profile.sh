#!/usr/bin/env bash
# Remove a Web TG profile by name from .data/web-tg/profiles.json.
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
  echo "Usage: $0 <name>" >&2
  echo "  Removes profile from ${WEB_TG_PROFILES}" >&2
  exit 1
fi
validate_client_name "${NAME}"

if [[ ! -f "${WEB_TG_PROFILES}" ]]; then
  echo "[web-tg-remove] no profiles file: ${WEB_TG_PROFILES}" >&2
  exit 1
fi

python3 - <<'PY' "${WEB_TG_PROFILES}" "${NAME}"
import json, sys
from pathlib import Path

path = Path(sys.argv[1])
name = sys.argv[2]
data = json.loads(path.read_text() or '{"profiles":[]}')
profiles = data.get("profiles") or []
kept = [p for p in profiles if p.get("name") != name]
removed = len(profiles) - len(kept)
if removed == 0:
    print(f"[web-tg-remove] unknown profile: {name}", file=sys.stderr)
    print(f"  List: make web-tg-list", file=sys.stderr)
    sys.exit(1)
if not kept:
    print("[web-tg-remove] refusing to delete the last profile (render needs ≥1).", file=sys.stderr)
    print("  Add another first, or set ENABLE_WEB_TG=0.", file=sys.stderr)
    sys.exit(1)
data["profiles"] = kept
path.write_text(json.dumps(data, indent=2) + "\n")
print(f"[web-tg-remove] removed name={name}  remaining={len(kept)}")
print("\033[1;31m[web-tg-remove] REQUIRED: make web-tg-ensure\033[0m")
print("\033[1;31m[web-tg-remove] Without ensure the removed profile is STILL live on the host.\033[0m")
PY
chmod 600 "${WEB_TG_PROFILES}"
