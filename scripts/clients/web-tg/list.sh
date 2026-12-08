#!/usr/bin/env bash
# List Web TG profiles (.data/web-tg/profiles.json).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../../lib/paths.sh
source "${SCRIPT_DIR}/../../lib/paths.sh"
# shellcheck source=../../lib/common.sh
source "${SCRIPT_DIR}/../../lib/common.sh"
# shellcheck source=../../lib/web-tg-common.sh
source "${SCRIPT_DIR}/../../lib/web-tg-common.sh"

web_tg_load_env

printf '%-12s  %s\n' 'HOSTNAME' "${WEB_TG_HOSTNAME:-?(set WEB_TG_HOSTNAME)}"
printf '%-12s  %s\n' 'BIND_IP' "${WEB_TG_BIND_IP:-?}"
printf '%-12s  %s\n' 'ENABLED' "${ENABLE_WEB_TG}"
echo

if [[ ! -f "${WEB_TG_PROFILES}" ]]; then
  echo "[web-tg-list] no profiles: ${WEB_TG_PROFILES}"
  echo "  Add: make web-tg-add NAME=default"
  exit 0
fi

python3 - <<'PY' "${WEB_TG_PROFILES}"
import json, sys
from pathlib import Path

def mask(s: str) -> str:
    if len(s) <= 8:
        return "********"
    return f"{s[:8]}…{s[-4:]}"

data = json.loads(Path(sys.argv[1]).read_text())
profiles = data.get("profiles") or []
print(f"{'#':<4} {'NAME':<20} {'SECRET':<24} {'BACKEND':<22} {'CARRIER'}")
print(f"{'-'*4:<4} {'-'*20:<20} {'-'*24:<24} {'-'*22:<22} {'-'*8}")
for i, p in enumerate(profiles, 1):
    print(f"{i:<4} {p.get('name',''):<20} {mask(str(p.get('secret',''))):<24} {p.get('backend',''):<22} {p.get('carrier_mode','https')}")
print(f"\n[web-tg-list] {len(profiles)} profile(s)  file={sys.argv[1]}")
print("  Apply: make web-tg-ensure")
PY
