#!/usr/bin/env bash
# L1 AWG_KMOD_HOST — amneziawg.ko and modules-load.d/amneziawg.conf.
# Controlled by ENABLE_AWG_KMOD_HOST at deploy-host time (default on).
# Teardown symmetry: deploy-host (=0), kmod-remove, host-remove (via kmod_remove_run).

_host_awg_kmod_lib_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=host-artifacts.sh
source "${_host_awg_kmod_lib_dir}/host-artifacts.sh"
# shellcheck source=paths.sh
source "${_host_awg_kmod_lib_dir}/paths.sh"
# shellcheck source=host-network.sh
source "${_host_awg_kmod_lib_dir}/host-network.sh"

_host_l1_modprobe() {
  "${MODPROBE:-modprobe}" "$@"
}

_host_l1_depmod() {
  "${DEPMOD:-depmod}" "$@"
}

host_l1_modules_load_conf() {
  printf '%s' "${AMNEZIAWG_MODULES_LOAD_CONF:-/etc/modules-load.d/amneziawg.conf}"
}

host_l1_module_path() {
  local kver="${1:-$(uname -r)}"
  local root="${HOST_L1_MODULES_ROOT:-/lib/modules}"
  # MODULE_PATH override applies only to the running-kernel probe (unit tests).
  if [[ -n "${MODULE_PATH:-}" && "${kver}" == "$(uname -r)" ]]; then
    printf '%s' "${MODULE_PATH}"
    return 0
  fi
  printf '%s' "${root}/${kver}/extra/amneziawg.ko"
}

host_l1_proc_modules() {
  printf '%s' "${PROC_MODULES:-/proc/modules}"
}

# Capability probe (ADR F): module resolves and vermagic matches target kver.
# Overridable via MODULE_PATH / MODPROBE / MODINFO for tests.
host_l1_modinfo() {
  "${MODINFO:-modinfo}" "$@"
}

# Returns 0 if amneziawg is usable for kver (file or module name + vermagic).
host_l1_capability_probe() {
  local kver="${1:-$(uname -r)}"
  local path vermagic
  path="$(host_l1_module_path "${kver}")"
  if [[ -f "${path}" ]]; then
    vermagic="$(host_l1_modinfo -F vermagic "${path}" 2>/dev/null | awk "{print \$1}")"
    [[ -n "${vermagic}" && "${vermagic}" == "${kver}" ]]
    return $?
  fi
  # Fallback: module name resolution (running kernel only is meaningful for load).
  if [[ "${kver}" == "$(uname -r)" ]]; then
    vermagic="$(host_l1_modinfo -F vermagic amneziawg 2>/dev/null | awk "{print \$1}")"
    [[ -n "${vermagic}" && "${vermagic}" == "${kver}" ]]
    return $?
  fi
  return 1
}

# List kernel releases under /lib/modules missing a capable amneziawg.ko
host_l1_kernels_missing_kmod() {
  local dir kver
  local modules_root="${HOST_L1_MODULES_ROOT:-/lib/modules}"
  for dir in "${modules_root}"/*; do
    [[ -d "${dir}" ]] || continue
    kver="$(basename "${dir}")"
    if ! host_l1_capability_probe "${kver}"; then
      printf "%s\n" "${kver}"
    fi
  done
}

host_l1_artifacts_present() {
  [[ -f "$(host_l1_modules_load_conf)" ]] \
    || [[ -f "$(host_l1_module_path)" ]]
}

_host_l1_awg_container_running() {
  _host_docker ps --format '{{.Names}}' 2>/dev/null | grep -qx "${AWG_CONTAINER}"
}

_host_l1_container_block_message() {
  local stack_repo="${HOST_REMOVE_STACK_REPO:-${REPO_ROOT}}"
  local stack_env="${HOST_REMOVE_STACK_ENV:-${stack_repo}/.data/.env}"
  local stack_compose="${stack_repo}/.data/build/docker-compose.yml"

  log_error "Container '${AWG_CONTAINER}' is running. Stop the stack first:"
  if [[ -f "${stack_compose}" ]]; then
    log_error "  cd ${stack_repo} && make down"
    log_error "  # or: docker compose -f ${stack_compose} --env-file ${stack_env} stop ${AWG_SERVICE}"
  else
    log_error "  docker stop ${AWG_CONTAINER}"
  fi
}

host_l1_install() {
  local modules_load_conf
  modules_load_conf="$(host_l1_modules_load_conf)"

  if grep -q '^amneziawg ' "$(host_l1_proc_modules)" 2>/dev/null; then
    log_info "AmneziaWG kernel module already loaded."
  elif _host_l1_modprobe amneziawg 2>/dev/null; then
    log_info "AmneziaWG kernel module loaded from existing install."
  else
    log_info "Building AmneziaWG kernel module via rebuild-amneziawg.sh…"
    "${REBUILD_SCRIPT}"
  fi

  if [[ ! -f "${modules_load_conf}" ]]; then
    echo amneziawg > "${modules_load_conf}"
    log_info "Persisted module autoload: ${modules_load_conf}"
  fi

  host_l1_build_plane_install "${REPO_ROOT}"
}

host_l1_teardown() {
  local kernel_version modules_load_conf module_path proc_modules

  kernel_version="$(uname -r)"
  modules_load_conf="$(host_l1_modules_load_conf)"
  module_path="$(host_l1_module_path "${kernel_version}")"
  proc_modules="$(host_l1_proc_modules)"

  if _host_l1_awg_container_running; then
    _host_l1_container_block_message
    return 1
  fi

  log_info "Removing AmneziaWG kernel module (kernel ${kernel_version})…"

  if grep -q '^amneziawg ' "${proc_modules}" 2>/dev/null; then
    log_info "Unloading amneziawg module…"
    if ! _host_l1_modprobe -r amneziawg; then
      log_error "modprobe -r amneziawg failed."
      log_error "Ensure no awg0 / WireGuard interfaces are up, then retry."
      return 1
    fi
    log_info "Module unloaded."
  else
    log_info "Module not loaded."
  fi

  if [[ -f "${modules_load_conf}" ]]; then
    rm -f "${modules_load_conf}"
    log_info "Removed ${modules_load_conf}"
  fi

  if [[ -f "${module_path}" ]]; then
    rm -f "${module_path}"
    _host_l1_depmod -a "${kernel_version}" 2>/dev/null || _host_l1_depmod -a
    log_info "Removed ${module_path}"
  else
    log_info "No module file at ${module_path}"
  fi

  host_l1_build_plane_teardown

  return 0
}

host_l1_build_plane_install() {
  local repo_root="${1:-${REPO_ROOT}}"
  local unit_src hook_src missing_src unit_path
  unit_src="${repo_root}/scripts/deployment/vpn-awg-kmod-build.service"
  hook_src="${repo_root}/scripts/deployment/vpn-awg-kmod-apt-hook.sh"
  missing_src="${repo_root}/scripts/deployment/vpn-awg-kmod-build-missing.sh"
  local apt_src="${repo_root}/config/apt/99vpn-awg-kmod"

  [[ -f "${unit_src}" && -f "${hook_src}" && -f "${missing_src}" && -f "${apt_src}" ]] || {
    log_error "Missing kmod build-plane sources under ${repo_root}"
    return 1
  }

  mkdir -p "$(dirname "${HOST_KMOD_APT_HOOK_BIN}")" \
    "$(dirname "${HOST_KMOD_BUILD_MISSING_BIN}")" \
    "$(dirname "${HOST_KMOD_APT_HOOK}")" \
    "$(dirname "$(host_systemd_unit_path "${HOST_KMOD_BUILD_UNIT}")")"
  install -m 0755 "${hook_src}" "${HOST_KMOD_APT_HOOK_BIN}"
  install -m 0755 "${missing_src}" "${HOST_KMOD_BUILD_MISSING_BIN}"
  install -m 0644 "${apt_src}" "${HOST_KMOD_APT_HOOK}"

  unit_path="$(host_systemd_unit_path "${HOST_KMOD_BUILD_UNIT}")"
  # Single owner: scripts/deployment/vpn-awg-kmod-build.service (pins via .data/.env).
  install -m 0644 "${unit_src}" "${unit_path}"

  _host_systemctl daemon-reload
  # Do not enable-on-boot: apt hook / manual start only (avoids boot-path build).
  log_info "Installed build plane: ${HOST_KMOD_BUILD_UNIT}, ${HOST_KMOD_APT_HOOK}"
}

host_l1_build_plane_teardown() {
  local unit_path
  unit_path="$(host_systemd_unit_path "${HOST_KMOD_BUILD_UNIT}")"
  if host_systemd_unit_present "${HOST_KMOD_BUILD_UNIT}"; then
    _host_systemctl disable --now "${HOST_KMOD_BUILD_UNIT}" >/dev/null 2>&1 || true
    host_systemd_unit_remove "${HOST_KMOD_BUILD_UNIT}" || true
  elif [[ -f "${unit_path}" ]]; then
    rm -f "${unit_path}"
  fi
  rm -f "${HOST_KMOD_APT_HOOK}" "${HOST_KMOD_APT_HOOK_BIN}" "${HOST_KMOD_BUILD_MISSING_BIN}"
  _host_systemctl daemon-reload 2>/dev/null || true
  log_info "Removed kmod build plane (apt hook + unit + helper)"
}

