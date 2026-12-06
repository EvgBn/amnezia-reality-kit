#!/usr/bin/env bash
# Soft guard + --kver dry-run (no Docker build).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
REBUILD="${ROOT}/scripts/maintenance/rebuild-amneziawg.sh"
fail=0

assert_contains() {
  local name="$1" hay="$2" needle="$3"
  if grep -Fq -- "${needle}" <<<"${hay}"; then
    echo "OK  ${name}"
  else
    echo "FAIL ${name}: missing '${needle}'" >&2
    echo "${hay}" >&2
    fail=1
  fi
}

# Needs root for script's EUID check — skip if not root / no passwordless sudo.
if [[ "${EUID}" -ne 0 ]]; then
  if ! sudo -n true 2>/dev/null; then
    echo "SKIP test_rebuild_kver_guard (need root or passwordless sudo)"
    exit 0
  fi
  SUDO=(sudo -n)
else
  SUDO=()
fi

running="$(uname -r)"
# Pick another modules tree if present
other=""
for d in /lib/modules/*; do
  base="$(basename "${d}")"
  if [[ "${base}" != "${running}" && -d "${d}" ]]; then
    other="${base}"
    break
  fi
done

out="$("${SUDO[@]}" "${REBUILD}" --help 2>&1 || true)"
assert_contains "help --kver" "${out}" "--kver"

# Dry-run running kernel
out="$("${SUDO[@]}" "${REBUILD}" --dry-run 2>&1)"
assert_contains "dry running target" "${out}" "target_kver=${running}"
assert_contains "dry load yes" "${out}" "load_after_install=yes"

if [[ -n "${other}" ]]; then
  out="$("${SUDO[@]}" "${REBUILD}" --kver "${other}" --dry-run 2>&1)"
  assert_contains "dry other target" "${out}" "target_kver=${other}"
  assert_contains "dry load no" "${out}" "load_after_install=no"
  assert_contains "dry guard skipped" "${out}" "container_blocks=0"
else
  echo "SKIP cross-kver (only one /lib/modules tree)"
fi

# Missing modules tree
out="$("${SUDO[@]}" "${REBUILD}" --kver "9.9.9-missing-generic" --dry-run 2>&1 || true)"
if grep -Fq "No /lib/modules/9.9.9-missing-generic" <<<"${out}"; then
  echo "OK  missing modules tree"
else
  # dry-run is after modules check — should have failed before dry-run message
  if grep -Fq "No /lib/modules" <<<"${out}"; then
    echo "OK  missing modules tree"
  else
    echo "FAIL missing modules tree" >&2
    echo "${out}" >&2
    fail=1
  fi
fi

exit "${fail}"
