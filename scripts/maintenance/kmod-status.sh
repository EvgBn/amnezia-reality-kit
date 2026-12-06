#!/usr/bin/env bash
# Declared (env) vs installed (modinfo) vs vermagic for AmneziaWG kmod.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../lib/paths.sh
source "${SCRIPT_DIR}/../lib/paths.sh"
# shellcheck source=../lib/common.sh
source "${SCRIPT_DIR}/../lib/common.sh"
# shellcheck source=../lib/versions.sh
source "${SCRIPT_DIR}/../lib/versions.sh"

amneziawg_kmod_release_load_env "${ENV_FILE}"

declared="$(amneziawg_kmod_release_effective 2>/dev/null || true)"
kver="$(uname -r)"
module_path="/lib/modules/${kver}/extra/amneziawg.ko"
installed=""
vermagic=""
loaded="no"

if command -v modinfo >/dev/null 2>&1; then
  if [[ -f "${module_path}" ]]; then
    installed="$(modinfo -F version "${module_path}" 2>/dev/null || true)"
    vermagic="$(modinfo -F vermagic "${module_path}" 2>/dev/null || true)"
  else
    installed="$(modinfo -F version amneziawg 2>/dev/null || true)"
    vermagic="$(modinfo -F vermagic amneziawg 2>/dev/null || true)"
  fi
fi
if grep -q '^amneziawg ' /proc/modules 2>/dev/null; then
  loaded="yes"
fi

printf 'kernel:     %s\n' "${kver}"
printf 'declared:   %s\n' "${declared:-"(unset — set AMNEZIAWG_KMOD_RELEASE in .data/.env)"}"
printf 'installed:  %s\n' "${installed:-"(none)"}"
printf 'vermagic:   %s\n' "${vermagic:-"(n/a)"}"
printf 'loaded:     %s\n' "${loaded}"
printf 'module_path:%s\n' "${module_path}"

if [[ -z "${declared}" ]]; then
  log_error "No concrete kmod pin (AMNEZIAWG_KMOD_RELEASE)."
  exit 2
fi
if [[ -z "${installed}" ]]; then
  log_error "No installed amneziawg.ko for ${kver}."
  exit 1
fi
dn="$(amneziawg_kmod_version_normalize "${declared}")"
in="$(amneziawg_kmod_version_normalize "${installed}")"
if [[ "${dn}" != "${in}" ]]; then
  log_error "Drift: declared=${declared} installed=${installed}"
  exit 1
fi
log_info "Pin matches installed module."
