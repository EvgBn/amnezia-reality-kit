#!/usr/bin/env bash
# Unit tests for L2 STACK_AUTOBOOT (host_l2_install / host_l2_teardown).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
_LIB="$(cd "$(dirname "$0")/../lib" && pwd)"

# shellcheck source=../lib/fixture-env.sh
source "${_LIB}/fixture-env.sh"
# shellcheck source=../../scripts/lib/common.sh
source "${REPO_ROOT}/scripts/lib/common.sh"

fail() { echo "FAIL: $1" >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

fixture_host_network_sandbox "${TMP}"
export HOST_ENV_FILE="${TMP}/etc/vpn-bridge/env"
export HOST_ENSURE_WRAPPER="${TMP}/usr/local/sbin/vpn-stack-ensure"
export HOST_ROUTE_ENSURE="${TMP}/usr/local/sbin/vpn-awg-route-ensure"
export HOST_KMOD_NOTIFY_BIN="${TMP}/usr/local/sbin/vpn-awg-kmod-notify"
export HOST_KMOD_MOTD="${TMP}/etc/update-motd.d/60-vpn-awg-kmod"
export KMOD_STATE_DIR="${TMP}/var/lib/vpn-bridge"
export HOST_SYSTEMD_DIR="${TMP}/systemd"
mkdir -p "$(dirname "${HOST_ENV_FILE}")" "$(dirname "${HOST_ENSURE_WRAPPER}")" \
  "$(dirname "${HOST_KMOD_MOTD}")" "${KMOD_STATE_DIR}" "${HOST_SYSTEMD_DIR}"

# shellcheck source=../../scripts/lib/host-autoboot.sh
source "${REPO_ROOT}/scripts/lib/host-autoboot.sh"

REPO_FAKE="${TMP}/repo"
mkdir -p "${REPO_FAKE}/scripts/deployment"
for f in vpn-stack-ensure.sh vpn-awg-kmod-notify.sh vpn-awg-kmod-notify.service \
         motd-vpn-awg-kmod.sh vpn-awg-route-ensure.sh vpn-awg-route.service; do
  cp "${REPO_ROOT}/scripts/deployment/${f}" "${REPO_FAKE}/scripts/deployment/"
done

host_l2_install "${REPO_FAKE}" "${REPO_FAKE}/scripts/deployment" \
  || fail "host_l2_install failed"

[[ -f "${HOST_ENV_FILE}" ]] || fail "env file missing after install"
grep -q "^REPO_ROOT=${REPO_FAKE}$" "${HOST_ENV_FILE}" || fail "REPO_ROOT not written"
[[ -x "${HOST_ENSURE_WRAPPER}" ]] || fail "wrapper not installed"
host_systemd_unit_present "${HOST_BOOT_UNIT}" || fail "boot unit missing after install"
[[ -x "${HOST_ROUTE_ENSURE}" ]] || fail "route ensure missing after install"
host_systemd_unit_present "${HOST_ROUTE_UNIT}" || fail "route unit missing after install"
[[ -x "${HOST_KMOD_NOTIFY_BIN}" ]] || fail "notify helper missing"
grep -q OnFailure= "$(host_systemd_unit_path "${HOST_BOOT_UNIT}")" || fail "OnFailure missing on boot unit"

host_l2_teardown || fail "host_l2_teardown failed"
[[ -f "${HOST_ENV_FILE}" ]] && fail "env file should be removed"
[[ -f "${HOST_ENSURE_WRAPPER}" ]] && fail "wrapper should be removed"
[[ -f "${HOST_ROUTE_ENSURE}" ]] && fail "route ensure should be removed"
host_systemd_unit_present "${HOST_BOOT_UNIT}" && fail "boot unit should be removed"

host_l2_teardown || fail "idempotent teardown should succeed"

LEGACY="${HOST_SYSTEMD_DIR}/amneziawg-module.service"
echo '[Unit]' > "${LEGACY}"
host_l2_install "${REPO_FAKE}" "${REPO_FAKE}/scripts/deployment" \
  || fail "install after legacy unit failed"
[[ -f "${LEGACY}" ]] && fail "legacy unit should be migrated away"

host_l2_artifacts_present || fail "artifacts should be present after install"
host_l2_teardown >/dev/null
host_l2_artifacts_present && fail "artifacts should be absent after teardown"

echo "OK: test_host_autoboot"
