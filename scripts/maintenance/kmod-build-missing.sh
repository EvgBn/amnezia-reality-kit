#!/usr/bin/env bash
# Build plane: install amneziawg.ko for every /lib/modules/<kver> failing capability probe.
# Invoked async from apt Post-Invoke (systemctl start --no-block) or: sudo make kmod-build-missing
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../lib/paths.sh
source "${SCRIPT_DIR}/../lib/paths.sh"
# shellcheck source=../lib/common.sh
source "${SCRIPT_DIR}/../lib/common.sh"
# shellcheck source=../lib/versions.sh
source "${SCRIPT_DIR}/../lib/versions.sh"
# shellcheck source=../lib/host-awg-kmod.sh
source "${SCRIPT_DIR}/../lib/host-awg-kmod.sh"

if [[ "${EUID}" -ne 0 ]]; then
  log_error "Run as root: sudo $0"
  exit 1
fi

amneziawg_kmod_release_load_env "${ENV_FILE}"
if ! require_amneziawg_kmod_pin >/dev/null; then
  exit 1
fi

REBUILD="${REBUILD_SCRIPT:-${MAINTENANCE_DIR}/rebuild-amneziawg.sh}"
missing=()
while IFS= read -r kver; do
  [[ -n "${kver}" ]] || continue
  missing+=("${kver}")
done < <(host_l1_kernels_missing_kmod)

if [[ "${#missing[@]}" -eq 0 ]]; then
  log_info "All /lib/modules/* have capable amneziawg.ko — nothing to build."
  exit 0
fi

log_info "Kernels without capable amneziawg.ko: ${missing[*]}"
rc=0
for kver in "${missing[@]}"; do
  log_info "Building amneziawg.ko for ${kver}…"
  if ! "${REBUILD}" --kver "${kver}"; then
    log_error "rebuild failed for ${kver}"
    rc=1
  fi
done
exit "${rc}"
