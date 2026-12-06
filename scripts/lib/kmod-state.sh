#!/usr/bin/env bash
# Readable kmod/boot state for MOTD and operators without sudo (mode 644).
# shellcheck disable=SC2034

KMOD_STATE_DIR="${KMOD_STATE_DIR:-/var/lib/vpn-bridge}"
KMOD_STATE_FILE="${KMOD_STATE_FILE:-${KMOD_STATE_DIR}/kmod-state}"
KMOD_MOTD_SCRIPT="${KMOD_MOTD_SCRIPT:-/etc/update-motd.d/60-vpn-awg-kmod}"

kmod_state_write() {
  local status="${1:?status}"
  local detail="${2:-}"
  local dir file
  dir="$(dirname "${KMOD_STATE_FILE}")"
  mkdir -p "${dir}"
  file="${KMOD_STATE_FILE}"
  {
    echo "status=${status}"
    echo "detail=${detail}"
    echo "kernel=$(uname -r)"
    echo "time=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "fix=sudo make kmod-status; sudo make kmod-build"
  } > "${file}.tmp"
  chmod 644 "${file}.tmp"
  mv -f "${file}.tmp" "${file}"
}

kmod_state_clear_ok() {
  kmod_state_write "ok" "amneziawg loaded for $(uname -r)"
}
