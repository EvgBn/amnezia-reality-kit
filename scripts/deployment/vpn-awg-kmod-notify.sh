#!/usr/bin/env bash
# OnFailure helper for vpn-stack-boot — write MOTD-visible state (no secrets).
set -euo pipefail
STATE_DIR="${KMOD_STATE_DIR:-/var/lib/vpn-bridge}"
STATE_FILE="${KMOD_STATE_FILE:-${STATE_DIR}/kmod-state}"
mkdir -p "${STATE_DIR}"
{
  echo "status=failed"
  echo "detail=vpn-stack-boot.service failed — VPN plane may be down"
  echo "kernel=$(uname -r 2>/dev/null || echo unknown)"
  echo "time=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "fix=sudo journalctl -u vpn-stack-boot.service -b --no-pager | tail -40"
  echo "fix2=sudo make kmod-status; sudo make kmod-build"
} > "${STATE_FILE}.tmp"
chmod 644 "${STATE_FILE}.tmp"
mv -f "${STATE_FILE}.tmp" "${STATE_FILE}"
# Touch a flag file MOTD always reads
logger -t vpn-awg-kmod "vpn-stack-boot failed; state written to ${STATE_FILE}"
exit 0
