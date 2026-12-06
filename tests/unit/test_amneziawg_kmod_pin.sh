#!/usr/bin/env bash
# Unit: AMNEZIAWG_KMOD_RELEASE pin helpers (ADR E).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=../../scripts/lib/versions.sh
source "${ROOT}/scripts/lib/versions.sh"

fail=0
assert() {
  local name="$1" cond="$2"
  if eval "${cond}"; then
    echo "OK  ${name}"
  else
    echo "FAIL ${name}: ${cond}" >&2
    fail=1
  fi
}

# is_pin
assert "empty not pin" '! amneziawg_kmod_release_is_pin ""'
assert "latest not pin" '! amneziawg_kmod_release_is_pin latest'
assert "vtag is pin" 'amneziawg_kmod_release_is_pin v3.1.20261113'

# effective prefers KMOD
unset AMNEZIAWG_KMOD_RELEASE AMNEZIAWG_RELEASE ALLOW_AWG_KMOD_LATEST || true
AMNEZIAWG_RELEASE=v3.1.20260812
AMNEZIAWG_KMOD_RELEASE=v3.1.20261113
eff="$(amneziawg_kmod_release_effective)"
assert "prefer KMOD" '[[ "${eff}" == "v3.1.20261113" ]]'

unset AMNEZIAWG_KMOD_RELEASE
eff="$(amneziawg_kmod_release_effective)"
assert "legacy RELEASE pin" '[[ "${eff}" == "v3.1.20260812" ]]'

AMNEZIAWG_RELEASE=latest
assert "latest RELEASE fails effective" '! amneziawg_kmod_release_effective'

# require fails without pin
unset AMNEZIAWG_KMOD_RELEASE AMNEZIAWG_RELEASE
assert "require fails" '! require_amneziawg_kmod_pin >/dev/null 2>&1'

ALLOW_AWG_KMOD_LATEST=1
assert "allow latest interactive" 'require_amneziawg_kmod_pin >/dev/null'

# normalize
assert "normalize strip v" '[[ "$(amneziawg_kmod_version_normalize v3.1.20261113)" == "3.1.20261113" ]]'
assert "normalize strip -NN" '[[ "$(amneziawg_kmod_version_normalize 3.1.20261113-02)" == "3.1.20261113" ]]'

# load_env fills unset only
tmp="$(mktemp)"
printf 'AMNEZIAWG_KMOD_RELEASE=v3.1.20261113\nAMNEZIAWG_RELEASE=v3.1.20260812\n' > "${tmp}"
unset AMNEZIAWG_KMOD_RELEASE AMNEZIAWG_RELEASE ALLOW_AWG_KMOD_LATEST
amneziawg_kmod_release_load_env "${tmp}"
assert "load KMOD" '[[ "${AMNEZIAWG_KMOD_RELEASE}" == "v3.1.20261113" ]]'
assert "load RELEASE" '[[ "${AMNEZIAWG_RELEASE}" == "v3.1.20260812" ]]'
AMNEZIAWG_KMOD_RELEASE=v9.9.9
amneziawg_kmod_release_load_env "${tmp}"
assert "load does not override" '[[ "${AMNEZIAWG_KMOD_RELEASE}" == "v9.9.9" ]]'
rm -f "${tmp}"

exit "${fail}"
