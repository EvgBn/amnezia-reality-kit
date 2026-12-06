#!/usr/bin/env bash
# SSOT: Web TG systemd unit basenames (restart/enable order).
# Sourced by web-tg-common.sh and host-artifacts.sh — no env side-effects.
# shellcheck shell=bash

# Order: firewall → backend → tproxy → caddy
WEB_TG_UNIT_NAMES=(tproxy-firewall web-tg-backend tproxy-server caddy)
