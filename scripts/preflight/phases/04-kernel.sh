#!/usr/bin/env bash
# Phase 4: AmneziaWG kernel module (awg0 in container).

preflight_phase_04_kernel() {
  phase_header "Phase 4: Kernel (AmneziaWG)"

  local kver module_path boot_label unit_file exec_path host_repo
  local declared_pin declared_n installed_raw installed_n missing miss
  kver="$(uname -r)"
  module_path="/lib/modules/${kver}/extra/amneziawg.ko"
  boot_label="${HOST_BOOT_UNIT%.service}"

  if preflight_l1_kmod_expected; then
    if grep -q '^amneziawg ' /proc/modules 2>/dev/null; then
      emit OK KERNEL amneziawg "module loaded"
    elif modprobe amneziawg 2>/dev/null; then
      emit OK KERNEL amneziawg "modprobe succeeded"
    else
      emit FAIL KERNEL amneziawg "module not available" \
        "sudo make kmod-build"
    fi

    if declare -F host_l1_capability_probe >/dev/null 2>&1 \
      && host_l1_capability_probe "${kver}"; then
      emit OK KERNEL amneziawg.ko "capable for ${kver} (vermagic ok)"
    elif [[ -f "${module_path}" ]]; then
      emit WARN KERNEL amneziawg.ko "present but vermagic mismatch for ${kver}" \
        "sudo make kmod-build"
    else
      emit WARN KERNEL amneziawg.ko "missing for ${kver}" \
        "sudo make kmod-build   # or: sudo make kmod-build KVER=<new> before reboot"
    fi

    # K9: scan all installed kernels
    if declare -F host_l1_kernels_missing_kmod >/dev/null 2>&1; then
      missing="$(host_l1_kernels_missing_kmod || true)"
      if [[ -z "${missing}" ]]; then
        emit OK KERNEL kmod-coverage "amneziawg.ko capable for all /lib/modules/*"
      else
        while IFS= read -r miss; do
          [[ -n "${miss}" ]] || continue
          if [[ "${miss}" == "${kver}" ]]; then
            emit FAIL KERNEL "kmod-missing:${miss}" "no capable module for running kernel" \
              "sudo make kmod-build"
          else
            emit WARN KERNEL "kmod-missing:${miss}" "no capable module — reboot to this kernel will break VPN" \
              "sudo make kmod-build KVER=${miss}"
          fi
        done <<<"${missing}"
      fi
    fi
  else
    emit SKIP KERNEL amneziawg "L1 kmod not deployed (no artifacts / AWG not in compose)"
  fi

  # Declared pin vs installed modinfo (K7 / ADR E).
  if declare -F amneziawg_kmod_release_load_env >/dev/null 2>&1; then
    amneziawg_kmod_release_load_env "${ENV_FILE}"
  fi
  declared_pin=""
  if declare -F amneziawg_kmod_release_effective >/dev/null 2>&1; then
    declared_pin="$(amneziawg_kmod_release_effective 2>/dev/null || true)"
  fi
  if [[ -n "${declared_pin}" ]]; then
    emit OK KERNEL kmod-pin "declared ${declared_pin}"
    installed_raw=""
    if command -v modinfo >/dev/null 2>&1; then
      installed_raw="$(modinfo -F version amneziawg 2>/dev/null || true)"
    fi
    if [[ -z "${installed_raw}" && -f "${module_path}" ]]; then
      installed_raw="$(modinfo -F version "${module_path}" 2>/dev/null || true)"
    fi
    if [[ -n "${installed_raw}" ]]; then
      declared_n="$(amneziawg_kmod_version_normalize "${declared_pin}")"
      installed_n="$(amneziawg_kmod_version_normalize "${installed_raw}")"
      if [[ "${declared_n}" == "${installed_n}" ]]; then
        emit OK KERNEL kmod-drift "declared=${declared_pin} installed=${installed_raw}"
      else
        emit WARN KERNEL kmod-drift "declared=${declared_pin} installed=${installed_raw}" \
          "sudo AMNEZIAWG_KMOD_RELEASE=${declared_pin} make kmod-build"
      fi
    else
      emit WARN KERNEL kmod-drift "declared=${declared_pin} installed=(none)" \
        "sudo AMNEZIAWG_KMOD_RELEASE=${declared_pin} make kmod-build"
    fi
  elif preflight_l1_kmod_expected; then
    emit WARN KERNEL kmod-pin "AMNEZIAWG_KMOD_RELEASE unset/latest" \
      "set AMNEZIAWG_KMOD_RELEASE=vX.Y.Z in .data/.env"
  fi

  if preflight_l2_autoboot_expected; then
    if preflight_boot_unit_enabled; then
    unit_file="/etc/systemd/system/${HOST_BOOT_UNIT}"
    exec_path="$(grep '^ExecStart=' "${unit_file}" 2>/dev/null | sed 's/^ExecStart=//' | tr -d '\r' || true)"
    if [[ -z "${exec_path}" || ! -x "${exec_path}" ]]; then
      emit FAIL KERNEL "${boot_label}" "ExecStart missing or not executable" \
        "sudo make deploy-host"
    elif [[ "${exec_path}" != "${HOST_ENSURE_WRAPPER}" ]]; then
      emit FAIL KERNEL "${boot_label}" "ExecStart not portable wrapper (got ${exec_path})" \
        "sudo make deploy-host"
    elif [[ ! -x "${VPN_STACK_BOOT_SCRIPT}" ]]; then
      emit FAIL KERNEL vpn-stack-boot "missing in clone (${VPN_STACK_BOOT_SCRIPT})" \
        "verify REPO_ROOT; sudo make deploy-host"
    elif preflight_boot_unit_failed; then
      emit FAIL KERNEL "${boot_label}" "unit failed" \
        "sudo journalctl -u ${HOST_BOOT_UNIT} -b --no-pager | tail -20; sudo make deploy-host"
    else
      emit OK KERNEL "${boot_label}" "unit enabled"
    fi

    wrapper_src="${REPO_ROOT}/scripts/deployment/vpn-stack-ensure.sh"
    if [[ -x "${HOST_ENSURE_WRAPPER}" && -f "${wrapper_src}" ]] \
      && ! cmp -s "${HOST_ENSURE_WRAPPER}" "${wrapper_src}" 2>/dev/null; then
      preflight_emit WARN KERNEL vpn-stack-ensure "installed wrapper differs from repo" \
        "sudo make deploy-host"
    fi

    if [[ -f "${HOST_ENV_FILE}" ]]; then
      host_repo="$(grep '^REPO_ROOT=' "${HOST_ENV_FILE}" 2>/dev/null | cut -d= -f2- | tr -d '\r' || true)"
      if [[ -z "${host_repo}" ]]; then
        emit WARN KERNEL vpn-bridge-env "REPO_ROOT missing" "sudo make deploy-host"
      elif [[ "${host_repo}" == "${REPO_ROOT}" ]]; then
        emit OK KERNEL vpn-bridge-env "REPO_ROOT matches repo"
      else
        emit FAIL KERNEL vpn-bridge-env "REPO_ROOT mismatch (env=${host_repo})" \
          "sudo make deploy-host"
      fi
    else
      emit WARN KERNEL vpn-bridge-env "missing ${HOST_ENV_FILE}" "sudo make deploy-host"
    fi
    else
      emit WARN KERNEL "${boot_label}" "unit not enabled" "sudo ENABLE_STACK_AUTOBOOT=1 make deploy-host"
    fi
  else
    emit SKIP KERNEL "${boot_label}" "autoboot disabled (no L2 artifacts)"
  fi
}
