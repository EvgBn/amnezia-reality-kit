#!/usr/bin/env bash
# Phase 12: Web TG (Caddy → tproxy → teleproxy-web) — optional.
# shellcheck shell=bash

preflight_phase_12_web_tg() {
  phase_header "Phase 12: Web TG"
  if [[ "$(parse_bool "${ENABLE_WEB_TG:-}" 0)" != "1" ]]; then
    emit SKIP WEB_TG phase "ENABLE_WEB_TG=0 (optional)"
    return
  fi
  preflight_check_web_tg_env
  preflight_check_web_tg_carrier_mode
  preflight_check_web_tg_units
  preflight_check_web_tg_listen
  preflight_check_web_tg_http
}
