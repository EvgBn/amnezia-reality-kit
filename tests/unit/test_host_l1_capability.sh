#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "${REPO_ROOT}/tests/lib/fixture-env.sh"
source "${REPO_ROOT}/scripts/lib/common.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT
fixture_host_network_sandbox_integration "${TMP}"
unset MODULE_PATH
export HOST_L1_MODULES_ROOT="${TMP}/lib/modules"
mkdir -p "${HOST_L1_MODULES_ROOT}/7.0.0-good/extra" \
  "${HOST_L1_MODULES_ROOT}/7.0.0-bad/extra" \
  "${HOST_L1_MODULES_ROOT}/7.0.0-empty/extra"
cat > "${TMP}/modinfo" <<'MI'
#!/usr/bin/env bash
field=""
path=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -F) field="$2"; shift 2 ;;
    *) path="$1"; shift ;;
  esac
done
[[ "${field}" == "vermagic" ]] || exit 0
case "${path}" in
  *7.0.0-good*) echo "7.0.0-good SMP" ;;
  *7.0.0-bad*)  echo "7.0.0-other SMP" ;;
esac
MI
chmod +x "${TMP}/modinfo"
export MODINFO="${TMP}/modinfo"
touch "${HOST_L1_MODULES_ROOT}/7.0.0-good/extra/amneziawg.ko"
touch "${HOST_L1_MODULES_ROOT}/7.0.0-bad/extra/amneziawg.ko"

source "${REPO_ROOT}/scripts/lib/host-awg-kmod.sh"

host_l1_capability_probe 7.0.0-good || { echo "FAIL good path=$(host_l1_module_path 7.0.0-good)"; exit 1; }
if host_l1_capability_probe 7.0.0-bad; then echo FAIL bad; exit 1; fi
if host_l1_capability_probe 7.0.0-empty; then echo FAIL empty; exit 1; fi
miss="$(host_l1_kernels_missing_kmod | tr '\n' ' ')"
echo "missing=[${miss}]"
echo "${miss}" | grep -q '7.0.0-bad' || { echo FAIL expect bad; exit 1; }
echo "${miss}" | grep -q '7.0.0-empty' || { echo FAIL expect empty; exit 1; }
echo "${miss}" | grep -q '7.0.0-good' && { echo FAIL good listed; exit 1; }
echo "OK: test_host_l1_capability"
