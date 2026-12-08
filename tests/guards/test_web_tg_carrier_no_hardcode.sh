#!/usr/bin/env bash
# Guard: carrier_mode is env/arg driven; shared validators exist.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
_LIB="$(cd "$(dirname "$0")/../lib" && pwd)"
# shellcheck source=../lib/assert.sh
source "${_LIB}/assert.sh"

ADD="${REPO_ROOT}/scripts/clients/web-tg/add-profile.sh"
SET="${REPO_ROOT}/scripts/clients/web-tg/set-carrier-mode.sh"
COMMON="${REPO_ROOT}/scripts/lib/web-tg-common.sh"
RENDER="${REPO_ROOT}/scripts/setup/web-tg/render.sh"
VERIFY="${REPO_ROOT}/scripts/maintenance/verify-web-tg-config.sh"
PREFLIGHT="${REPO_ROOT}/scripts/preflight/lib/web-tg.sh"

[[ -f "${ADD}" ]] || fail "missing add-profile.sh"
[[ -x "${SET}" ]] || fail "set-carrier-mode.sh missing or not executable"
[[ -f "${COMMON}" ]] || fail "missing web-tg-common.sh"

grep -q 'WEB_TG_CARRIER_MODE' "${ADD}" || fail "add-profile.sh must use WEB_TG_CARRIER_MODE"
grep -q 'web_tg_require_carrier_mode' "${ADD}" || fail "add-profile must call web_tg_require_carrier_mode"
grep -q 'web_tg_require_carrier_mode' "${SET}" || fail "set-carrier must call web_tg_require_carrier_mode"
grep -q 'web_tg_validate_carrier_profiles_file' "${COMMON}" || fail "common missing validate helper"
grep -q 'web_tg_carrier_modes_summary' "${COMMON}" || fail "common missing summary helper"
grep -q 'web_tg_validate_carrier_profiles_file' "${RENDER}" || fail "render must call validate helper"
grep -q 'web_tg_validate_carrier_profiles_file' "${VERIFY}" || fail "verify must call validate helper"
grep -q 'web_tg_carrier_modes_summary' "${PREFLIGHT}" || fail "preflight must call summary helper"

if grep -qE 'carrier_mode.: "https"' "${ADD}"; then
  fail "add-profile.sh hardcodes carrier_mode https JSON literal"
fi

TMPL="${REPO_ROOT}/config/web-tg/Caddyfile.tmpl"
[[ -f "${TMPL}" ]] || fail "missing Caddyfile.tmpl"
if grep -qE -- '-Upgrade|-Connection' "${TMPL}"; then
  fail "Caddyfile.tmpl strips Upgrade/Connection"
fi


# Allowlist SSOT: require/summary consume csv — no parallel hardcoded lists.
if grep -qE 'case "\$\{mode\}" in' "${COMMON}"; then
  fail "web_tg_require_carrier_mode must not use case allowlist; consume csv"
fi
if grep -qE 'valid = \{"https"' "${COMMON}"; then
  fail "summary must not hardcode valid= set; take csv from argv"
fi
grep -q 'sys.argv\[2\]' "${COMMON}" || fail "summary must read allowlist from argv (csv)"

CSV="$(sed -n 's/.*printf '\''%s'\'' "\([^"]*\)".*/\1/p' "${COMMON}" | head -1)"
[[ -n "${CSV}" ]] || fail "could not parse web_tg_carrier_modes_csv"
HELP_CSV="$(echo "${CSV}" | tr ',' '|')"
grep -qF "${HELP_CSV}" "${REPO_ROOT}/Makefile" || fail "Makefile help legend missing SSOT modes (${HELP_CSV})"

echo "OK: test_web_tg_carrier_no_hardcode"
