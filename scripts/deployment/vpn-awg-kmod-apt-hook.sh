#!/usr/bin/env bash
# DPkg::Post-Invoke — schedule async kmod build; never block apt.
# Coverage/vermagic decisions live in kmod-build-missing (capability probe).
set -euo pipefail

command -v systemctl >/dev/null 2>&1 || exit 0

# Already running / queued
if systemctl is-active --quiet vpn-awg-kmod-build.service 2>/dev/null; then
  exit 0
fi
if systemctl list-jobs 2>/dev/null | grep -q 'vpn-awg-kmod-build.service'; then
  exit 0
fi

# --no-block so dpkg is not stalled (ADR B.3). build-missing exits 0 when coverage OK.
systemctl start --no-block vpn-awg-kmod-build.service >/dev/null 2>&1 || true
exit 0
