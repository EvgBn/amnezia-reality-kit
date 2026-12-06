#!/usr/bin/env bash
# Stable systemd ExecStart — resolves repo from HOST_ENV_FILE, runs kmod-build-missing.
set -euo pipefail

readonly DEFAULT_HOST_ENV_FILE="/etc/vpn-bridge/env"
HOST_ENV_FILE="${HOST_ENV_FILE:-${DEFAULT_HOST_ENV_FILE}}"
readonly REL="scripts/maintenance/kmod-build-missing.sh"

if [[ ! -f "${HOST_ENV_FILE}" ]]; then
  echo "vpn-awg-kmod-build-missing: ${HOST_ENV_FILE} missing — run: sudo make deploy-host" >&2
  exit 1
fi
# shellcheck disable=SC1090
source "${HOST_ENV_FILE}"
if [[ -z "${REPO_ROOT:-}" ]]; then
  echo "vpn-awg-kmod-build-missing: REPO_ROOT unset in ${HOST_ENV_FILE}" >&2
  exit 1
fi
script="${REPO_ROOT}/${REL}"
if [[ ! -x "${script}" ]]; then
  echo "vpn-awg-kmod-build-missing: ${script} not found or not executable" >&2
  exit 1
fi
exec "${script}"
