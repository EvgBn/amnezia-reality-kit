#!/usr/bin/env bash
# Boot orchestration — testable via ENSURE_DOCKER, ENSURE_COMPOSE, ENSURE_* overrides.

# shellcheck source=stack-state.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stack-state.sh"
# shellcheck source=kmod-state.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/kmod-state.sh"
# shellcheck source=versions.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/versions.sh"

_ensure_docker() {
  "${ENSURE_DOCKER:-docker}" "$@"
}

_ensure_compose_cmd() {
  local -a args=(-f "${COMPOSE_FILE}")
  if [[ -f "${ENV_FILE}" ]]; then
    args+=(--env-file "${ENV_FILE}")
  fi
  if [[ -n "${ENSURE_COMPOSE_CMD:-}" ]]; then
    "${ENSURE_COMPOSE_CMD}" "${args[@]}" "$@"
    return
  fi
  _ensure_docker compose "${args[@]}" "$@"
}

ensure_awg_stack_enabled() {
  if [[ -f "${ENV_FILE}" ]]; then
    local val
    if val="$(parse_bool "${ENABLE_AMNEZIAWG:-}" 1)"; then
      [[ "${val}" == "1" ]]
      return
    fi
  fi
  if [[ -f "${COMPOSE_FILE}" ]]; then
    component_enabled "${AWG_SERVICE}" "${COMPOSE_FILE}"
    return
  fi
  return 0
}


ensure_wait_for_docker() {
  local i
  for i in $(seq 1 60); do
    if _ensure_docker info >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  log_warn "Docker not ready after 60s — skipping stack orchestration."
  return 1
}

ensure_orchestrate_stack_after_boot() {
  if [[ ! -f "${COMPOSE_FILE}" ]]; then
    log_info "Compose not found (${COMPOSE_FILE}) — module only; run make create-data && make start for the stack."
    return 0
  fi
  ensure_wait_for_docker || return 1

  log_info "Orchestrating stack (xray first, then awg/coredns with depends_on)…"
  if ! _ensure_compose_cmd up -d --wait "${XRAY_SERVICE}"; then
    log_error "compose up ${XRAY_SERVICE} failed."
    return 1
  fi

  # Docker daemon restart ignores depends_on — stop dependents for a clean compose-ordered start.
  _ensure_compose_cmd stop "${AWG_SERVICE}" coredns 2>/dev/null || true
  if _ensure_compose_cmd up -d --wait "${AWG_SERVICE}" coredns; then
    :
  else
    log_warn "${AWG_CONTAINER} not healthy after compose up — force-recreating…"
    if ! _ensure_compose_cmd up -d --force-recreate "${AWG_SERVICE}"; then
      log_error "compose force-recreate ${AWG_SERVICE} failed."
      return 1
    fi
    if ! _ensure_compose_cmd up -d --wait coredns; then
      log_error "compose up coredns failed after ${AWG_SERVICE} recreate."
      return 1
    fi
  fi

  # Route is vpn-awg-route.service (ADR H) — not applied from ensure-boot.
  if command -v systemctl >/dev/null 2>&1; then
    if ! systemctl is-active --quiet vpn-awg-route.service 2>/dev/null; then
      systemctl start --no-block vpn-awg-route.service 2>/dev/null || \
        log_warn "Host AWG route unit not active — run: sudo systemctl start vpn-awg-route.service (or make route)"
    fi
  fi
  return 0
}

ensure_amneziawg_module() {
  # Boot plane = load-only (ADR B.2). Build plane is rebuild-amneziawg.sh /
  # make kmod-build — never invoked from ensure-boot.
  local proc_modules="${ENSURE_PROC_MODULES:-/proc/modules}"
  local kver pin_hint

  if grep -q '^amneziawg ' "${proc_modules}"; then
    log_info "amneziawg module already loaded."
    kmod_state_clear_ok 2>/dev/null || true
    return 0
  fi
  if "${ENSURE_MODPROBE:-modprobe}" amneziawg 2>/dev/null && grep -q '^amneziawg ' "${proc_modules}"; then
    log_info "amneziawg module loaded from existing install."
    kmod_state_clear_ok 2>/dev/null || true
    return 0
  fi

  kver="$(uname -r)"
  # Best-effort hint for the operator; boot must not resolve upstream.
  pin_hint=""
  amneziawg_kmod_release_load_env "${ENV_FILE:-}"
  pin_hint="$(amneziawg_kmod_release_effective 2>/dev/null || true)"
  log_error "amneziawg module not available for kernel ${kver} (boot path does not rebuild)."
  if [[ -n "${pin_hint}" ]]; then
    log_error "  Fix: sudo AMNEZIAWG_KMOD_RELEASE=${pin_hint} make kmod-build"
    log_error "  Or prebuild before reboot: sudo make kmod-build KVER=${kver}"
  else
    log_error "  Fix: set AMNEZIAWG_KMOD_RELEASE=vX.Y.Z in .data/.env, then: sudo make kmod-build"
  fi
  kmod_state_write "failed" "amneziawg not available for ${kver}" 2>/dev/null || true
  return 1
}

ensure_boot_run() {
  local module_rc=0 stack_rc=0

  if ! ensure_awg_stack_enabled; then
    return 0
  fi

  ensure_amneziawg_module || module_rc=$?

  if stack_state_is_stopped; then
    log_info "Stack marked stopped (${STACK_STOPPED_FILE}) — skipping compose; run: make start"
    [[ "${module_rc}" -ne 0 ]] && return 1
    return 0
  fi

  ensure_orchestrate_stack_after_boot || stack_rc=$?

  if [[ "${module_rc}" -ne 0 || "${stack_rc}" -ne 0 ]]; then
    return 1
  fi
  return 0
}
