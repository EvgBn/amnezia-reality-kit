#!/usr/bin/env bash
# Single source of truth for host-level units and drop-ins (deploy-host / host-remove / preflight).
#
# Host bootstrap layers (deploy-host):
#   L0 BASE_HOST      — HOST_L0_* ; always on, no operator flag
#   L1 AWG_KMOD_HOST  — HOST_L1_DROPINS
#   L2 STACK_AUTOBOOT — HOST_BOOT_UNIT, HOST_ENSURE_WRAPPER, HOST_ENV_FILE
# shellcheck disable=SC2034

HOST_FIREWALL_UNIT="${HOST_FIREWALL_UNIT:-vpn-host-firewall.service}"
HOST_BOOT_UNIT="${HOST_BOOT_UNIT:-vpn-stack-boot.service}"
HOST_ROUTE_UNIT="${HOST_ROUTE_UNIT:-vpn-awg-route.service}"
HOST_ROUTE_ENSURE="${HOST_ROUTE_ENSURE:-/usr/local/sbin/vpn-awg-route-ensure}"

# L0 BASE_HOST — ip_forward sysctl.conf line is intentional (not tracked here).
HOST_L0_UNITS=(
  "${HOST_FIREWALL_UNIT}"
)
HOST_L0_DROPINS=(
  /etc/sysctl.d/99-vpn-conntrack.conf
  /etc/modprobe.d/vpn-conntrack.conf
  /etc/modules-load.d/vpn-conntrack.conf
)

# L1 AWG_KMOD_HOST
HOST_KMOD_BUILD_UNIT="${HOST_KMOD_BUILD_UNIT:-vpn-awg-kmod-build.service}"
HOST_KMOD_APT_HOOK="${HOST_KMOD_APT_HOOK:-/etc/apt/apt.conf.d/99vpn-awg-kmod}"
HOST_KMOD_APT_HOOK_BIN="${HOST_KMOD_APT_HOOK_BIN:-/usr/local/sbin/vpn-awg-kmod-apt-hook}"
HOST_KMOD_BUILD_MISSING_BIN="${HOST_KMOD_BUILD_MISSING_BIN:-/usr/local/sbin/vpn-awg-kmod-build-missing}"
HOST_L1_DROPINS=(
  /etc/modules-load.d/amneziawg.conf
  "${HOST_KMOD_APT_HOOK}"
)
HOST_L1_UNITS=(
  "${HOST_KMOD_BUILD_UNIT}"
)
HOST_L1_INSTALL_PATHS=(
  "${HOST_KMOD_APT_HOOK_BIN}"
  "${HOST_KMOD_BUILD_MISSING_BIN}"
)

# L2 STACK_AUTOBOOT — deploy-time flag ENABLE_STACK_AUTOBOOT (default on).
HOST_ENSURE_WRAPPER="${HOST_ENSURE_WRAPPER:-/usr/local/sbin/vpn-stack-ensure}"
HOST_ENV_FILE="${HOST_ENV_FILE:-/etc/vpn-bridge/env}"
HOST_L2_UNITS=(
  "${HOST_BOOT_UNIT}"
  "${HOST_ROUTE_UNIT}"
)
HOST_L2_LEGACY_UNITS=(
  amneziawg-module.service
)
HOST_L2_INSTALL_PATHS=(
  "${HOST_ENSURE_WRAPPER}"
  "${HOST_ENV_FILE}"
  "${HOST_ROUTE_ENSURE}"
)

# Previous boot unit names — alias of HOST_L2_LEGACY_UNITS (registry / guards).
HOST_BOOT_UNIT_LEGACY=(
  "${HOST_L2_LEGACY_UNITS[@]}"
)

HOST_DEPLOY_UNITS=(
  "${HOST_FIREWALL_UNIT}"
  "${HOST_BOOT_UNIT}"
  "${HOST_ROUTE_UNIT}"
)

HOST_LEGACY_UNITS=(
  "${HOST_BOOT_UNIT_LEGACY[@]}"
)

# host-remove: firewall + legacy units; L2 boot unit via host_l2_teardown; L1 kmod via kmod_remove_run.
HOST_REMOVE_SYSTEMD_UNITS=(
  "${HOST_FIREWALL_UNIT}"
  "${HOST_ROUTE_UNIT}"
  "${HOST_BOOT_UNIT_LEGACY[@]}"
)

HOST_ALL_KNOWN_UNITS=(
  "${HOST_DEPLOY_UNITS[@]}"
  "${HOST_LEGACY_UNITS[@]}"
  "${HOST_KMOD_BUILD_UNIT}"
)

HOST_DROPIN_FILES=(
  "${HOST_L0_DROPINS[@]}"
  "${HOST_L1_DROPINS[@]}"
)

# L2 install paths (alias for guards).
HOST_INSTALL_PATHS=(
  "${HOST_L2_INSTALL_PATHS[@]}"
)

# Preflight phase 6 legacy rows: unit|fix_hint (registry.sh builds deploy rows from HOST_DEPLOY_UNITS).
HOST_LEGACY_UNIT_HINTS=(
  "amneziawg-module.service|renamed to ${HOST_BOOT_UNIT} — sudo make deploy-host"
)

# L3 WEB_TG — installed by scripts/setup/web-tg/install-host.sh
# Derived from WEB_TG_UNIT_NAMES (scripts/lib/web-tg-units.sh) — do not hand-edit.
# shellcheck source=web-tg-units.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/web-tg-units.sh"
HOST_L3_WEB_TG_UNITS=()
for _web_tg_u in "${WEB_TG_UNIT_NAMES[@]}"; do
  HOST_L3_WEB_TG_UNITS+=("${_web_tg_u}.service")
done
unset _web_tg_u

# Include L3 in known units (after L3 definition).
HOST_ALL_KNOWN_UNITS+=("${HOST_L3_WEB_TG_UNITS[@]}")

# L3 drop-in installed beside caddy.service (not a standalone unit).
HOST_L3_WEB_TG_DROPINS=(
  /etc/systemd/system/caddy.service.d/20-kit.conf
)
