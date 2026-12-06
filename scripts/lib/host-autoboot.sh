#!/usr/bin/env bash
# L2 STACK_AUTOBOOT — /etc/vpn-bridge/env, vpn-stack-ensure wrapper, vpn-stack-boot.service.
# Controlled by ENABLE_STACK_AUTOBOOT at deploy-host time (default on).
# Teardown symmetry: deploy-host (=0), host-remove (host_l2_teardown).

_host_autoboot_lib_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=host-artifacts.sh
source "${_host_autoboot_lib_dir}/host-artifacts.sh"
# shellcheck source=host-network.sh
source "${_host_autoboot_lib_dir}/host-network.sh"

host_l2_artifacts_present() {
  [[ -f "${HOST_ENV_FILE}" ]] \
    || [[ -x "${HOST_ENSURE_WRAPPER}" ]] \
    || host_systemd_unit_present "${HOST_BOOT_UNIT}"
}

host_l2_teardown() {
  local unit f removed=0

  for unit in "${HOST_L2_UNITS[@]}" "${HOST_L2_LEGACY_UNITS[@]}"; do
    if host_systemd_unit_remove "${unit}"; then
      log_info "Removed ${unit}"
      removed=$((removed + 1))
    fi
  done
  if [[ "${removed}" -gt 0 ]]; then
    _host_systemctl daemon-reload >/dev/null 2>&1 || true
  fi

  for f in "${HOST_ENSURE_WRAPPER}" "${HOST_ENV_FILE}" "${HOST_ROUTE_ENSURE:-}"; do
    if [[ -n "${f}" && -f "${f}" ]]; then
      rm -f "${f}"
      log_info "Removed ${f}"
    fi
  done
  rm -f "${HOST_KMOD_NOTIFY_BIN:-/usr/local/sbin/vpn-awg-kmod-notify}" \
    "${HOST_KMOD_MOTD:-/etc/update-motd.d/60-vpn-awg-kmod}" 2>/dev/null || true
  host_systemd_unit_remove vpn-awg-kmod-notify.service 2>/dev/null || true
}

host_l2_install() {
  local repo_root="${1:?repo_root required}"
  local deploy_dir="${2:?deploy_dir required}"
  local wrapper_src="${deploy_dir}/vpn-stack-ensure.sh"
  local unit_path

  mkdir -p "$(dirname "${HOST_ENV_FILE}")"
  cat > "${HOST_ENV_FILE}" <<ENV
# Written by deploy-host.sh — do not commit
REPO_ROOT=${repo_root}
ENV
  chmod 644 "${HOST_ENV_FILE}"
  log_info "Wrote ${HOST_ENV_FILE}"

  for unit in "${HOST_L2_LEGACY_UNITS[@]}"; do
    if host_systemd_unit_present "${unit}"; then
      host_systemd_unit_remove "${unit}" || true
      log_info "Migrated away legacy boot unit ${unit}"
    fi
  done

  if [[ ! -f "${wrapper_src}" ]]; then
    log_error "Missing wrapper source: ${wrapper_src}"
    return 1
  fi
  mkdir -p "$(dirname "${HOST_ENSURE_WRAPPER}")"
  install -m 0755 "${wrapper_src}" "${HOST_ENSURE_WRAPPER}"
  log_info "Installed ${HOST_ENSURE_WRAPPER}"

  # Boot is load-only — pins come from .data/.env via rebuild/build-missing load_env.
  unit_path="$(host_systemd_unit_path "${HOST_BOOT_UNIT}")"
  # Failure visibility (ADR G) — paths overridable for tests.
  local notify_src motd_src notify_bin motd_path state_dir
  notify_src="${repo_root}/scripts/deployment/vpn-awg-kmod-notify.sh"
  motd_src="${repo_root}/scripts/deployment/motd-vpn-awg-kmod.sh"
  notify_bin="${HOST_KMOD_NOTIFY_BIN:-/usr/local/sbin/vpn-awg-kmod-notify}"
  motd_path="${HOST_KMOD_MOTD:-/etc/update-motd.d/60-vpn-awg-kmod}"
  state_dir="${KMOD_STATE_DIR:-/var/lib/vpn-bridge}"
  if [[ -f "${notify_src}" ]]; then
    if mkdir -p "$(dirname "${notify_bin}")" 2>/dev/null; then
      install -m 0755 "${notify_src}" "${notify_bin}"
      install -m 0644 "${repo_root}/scripts/deployment/vpn-awg-kmod-notify.service" \
        "$(host_systemd_unit_path vpn-awg-kmod-notify.service)"
      if [[ "${notify_bin}" != "/usr/local/sbin/vpn-awg-kmod-notify" ]]; then
        sed -i "s|^ExecStart=.*|ExecStart=${notify_bin}|" "$(host_systemd_unit_path vpn-awg-kmod-notify.service)" || true
      fi
    else
      log_warn "skip kmod notify helper (cannot write ${notify_bin})"
    fi
  fi
  if [[ -f "${motd_src}" ]]; then
    if mkdir -p "$(dirname "${motd_path}")" 2>/dev/null; then
      install -m 0755 "${motd_src}" "${motd_path}"
    else
      log_warn "skip MOTD (cannot write ${motd_path})"
    fi
  fi
  mkdir -p "${state_dir}" 2>/dev/null || true

  cat > "${unit_path}" <<UNIT
[Unit]
Description=VPN stack boot orchestration (compose)
After=docker.service network-online.target
Wants=network-online.target
Requires=docker.service
OnFailure=vpn-awg-kmod-notify.service

[Service]
Type=oneshot
RemainAfterExit=yes
EnvironmentFile=-${HOST_ENV_FILE}
ExecStart=${HOST_ENSURE_WRAPPER}

[Install]
WantedBy=multi-user.target
Alias=amneziawg-module.service
UNIT

  _host_systemctl daemon-reload
  _host_systemctl enable --now "${HOST_BOOT_UNIT}" >/dev/null
  log_info "Installed ${HOST_BOOT_UNIT} → ${HOST_ENSURE_WRAPPER} (repo via ${HOST_ENV_FILE})"

  # ADR H: host AWG route as its own unit (not a line in ensure-boot).
  local route_src route_unit_src
  route_src="${repo_root}/scripts/deployment/vpn-awg-route-ensure.sh"
  route_unit_src="${repo_root}/scripts/deployment/vpn-awg-route.service"
  if [[ -f "${route_src}" && -f "${route_unit_src}" ]]; then
    mkdir -p "$(dirname "${HOST_ROUTE_ENSURE}")"
    install -m 0755 "${route_src}" "${HOST_ROUTE_ENSURE}"
    install -m 0644 "${route_unit_src}" "$(host_systemd_unit_path "${HOST_ROUTE_UNIT}")"
    _host_systemctl daemon-reload
    _host_systemctl enable --now "${HOST_ROUTE_UNIT}" >/dev/null || \
      log_warn "Could not start ${HOST_ROUTE_UNIT} (docker network may be down) — run: make route"
    log_info "Installed ${HOST_ROUTE_UNIT} → ${HOST_ROUTE_ENSURE}"
  fi
}
