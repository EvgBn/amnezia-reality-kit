#!/bin/sh
# MOTD: AmneziaWG kmod / boot state (readable without sudo).
STATE="${KMOD_STATE_FILE:-/var/lib/vpn-bridge/kmod-state}"
[ -r "$STATE" ] || exit 0
status=$(grep '^status=' "$STATE" 2>/dev/null | head -1 | cut -d= -f2-)
[ -n "$status" ] || exit 0
case "$status" in
  ok|OK) exit 0 ;;
esac
echo
echo "⚠ VPN / AmneziaWG: status=${status}"
grep -E '^(detail|kernel|time|fix)' "$STATE" 2>/dev/null | sed 's/^/  /'
echo
