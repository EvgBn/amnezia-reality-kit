#!/usr/bin/env bash
# Stable systemd ExecStart/Stop for host AWG route (ADR H).
set -euo pipefail
readonly DEFAULT_HOST_ENV_FILE="/etc/vpn-bridge/env"
HOST_ENV_FILE="${HOST_ENV_FILE:-${DEFAULT_HOST_ENV_FILE}}"
readonly REL="scripts/maintenance/vpn-awg-route.sh"
ACTION="${1:-apply}"

if [[ ! -f "${HOST_ENV_FILE}" ]]; then
  echo "vpn-awg-route-ensure: ${HOST_ENV_FILE} missing" >&2
  exit 1
fi
# shellcheck disable=SC1090
source "${HOST_ENV_FILE}"
if [[ -z "${REPO_ROOT:-}" ]]; then
  echo "vpn-awg-route-ensure: REPO_ROOT unset" >&2
  exit 1
fi
script="${REPO_ROOT}/${REL}"
if [[ ! -x "${script}" ]]; then
  echo "vpn-awg-route-ensure: ${script} missing" >&2
  exit 1
fi
exec "${script}" "${ACTION}"
