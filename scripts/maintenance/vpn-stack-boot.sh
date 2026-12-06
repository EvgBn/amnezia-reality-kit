#!/usr/bin/env bash
# Boot-time guard invoked by vpn-stack-boot.service (installed by deploy-host.sh).
#
# 1. Load amneziawg.ko for the running kernel (modprobe only — no rebuild on boot).
# 2. Re-orchestrate the compose stack (depends_on is ignored on docker daemon restart).
# 3. Nudge vpn-awg-route.service if inactive (route unit is the apply owner).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# shellcheck source=../lib/paths.sh
source "${SCRIPT_DIR}/../lib/paths.sh"
# shellcheck source=../lib/common.sh
source "${SCRIPT_DIR}/../lib/common.sh"
# shellcheck source=../lib/ensure-boot.sh
source "${SCRIPT_DIR}/../lib/ensure-boot.sh"

ensure_boot_run
