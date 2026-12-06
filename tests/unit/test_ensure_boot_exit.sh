#!/usr/bin/env bash
# Unit tests for ensure_boot_run exit codes (no root, no Docker).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FIXTURES="${REPO_ROOT}/tests/fixtures/ensure-boot"
DATA_DIR="${REPO_ROOT}/.data"

# shellcheck source=../../scripts/lib/paths.sh
source "${REPO_ROOT}/scripts/lib/paths.sh"
# shellcheck source=../../scripts/lib/common.sh
source "${REPO_ROOT}/scripts/lib/common.sh"
# shellcheck source=../../scripts/lib/ensure-boot.sh
source "${REPO_ROOT}/scripts/lib/ensure-boot.sh"
# shellcheck source=../../scripts/lib/stack-state.sh
source "${REPO_ROOT}/scripts/lib/stack-state.sh"

fail() { echo "FAIL: $1" >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

PROC_MODULES="${TMP}/proc-modules"
COMPOSE_FILE="${TMP}/docker-compose.yml"
ENV_FILE="${TMP}/.env"
ROUTE_MOCK="${FIXTURES}/route-mock.sh"

printf 'amneziawg 0 0 - Live 0\n' > "${PROC_MODULES}"
printf 'services:\n  amneziawg:\n    image: x\n' > "${COMPOSE_FILE}"
printf 'ENABLE_AMNEZIAWG=1\nAMNEZIAWG_KMOD_RELEASE=v3.1.20261113\n' > "${ENV_FILE}"

export ENSURE_PROC_MODULES="${PROC_MODULES}"
export ENSURE_MODPROBE="${FIXTURES}/modprobe-mock.sh"
export ENSURE_COMPOSE_CMD="${FIXTURES}/ensure-compose-mock.sh"
export ENSURE_COMPOSE_FAIL=0
export ENSURE_DOCKER="${FIXTURES}/ensure-docker-mock.sh"
export REBUILD_SCRIPT="${FIXTURES}/rebuild-mock.sh"
export ROUTE_SCRIPT="${ROUTE_MOCK}"
export COMPOSE_FILE ENV_FILE

export STACK_STOPPED_FILE="${TMP}/.stack-stopped"
export DATA_DIR="${TMP}"

# module loaded + compose ok → success
ensure_boot_run || fail "expected success when compose ok"

# compose failure → boot run fails
export ENSURE_COMPOSE_FAIL=1
if ensure_boot_run >/dev/null 2>&1; then
  fail "expected failure when compose up fails"
fi

# no compose file → success (kmod-only path)
export ENSURE_COMPOSE_FAIL=0
COMPOSE_FILE="${TMP}/missing-compose.yml"
export COMPOSE_FILE
ensure_boot_run || fail "expected success without compose file"

# route is vpn-awg-route.service (ADR H) — ensure-boot must not fail if unit absent
export ENSURE_COMPOSE_FAIL=0
COMPOSE_FILE="${TMP}/docker-compose.yml"
export COMPOSE_FILE
ensure_boot_run || fail "missing route unit should not fail ensure_boot_run"

# stack stopped flag → skip compose, still success
stack_state_mark_stopped
export ENSURE_COMPOSE_FAIL=0
if ! ensure_boot_run >/dev/null 2>&1; then
  fail "expected success when stack marked stopped"
fi

# module missing → fail load-only; rebuild must NOT be invoked (ADR B.2 / K4)
rm -f "${STACK_STOPPED_FILE}"
: > "${PROC_MODULES}"
cat > "${TMP}/modprobe-fail.sh" <<'MP'
#!/usr/bin/env bash
exit 1
MP
chmod +x "${TMP}/modprobe-fail.sh"
export ENSURE_MODPROBE="${TMP}/modprobe-fail.sh"
REBUILD_LOG="${TMP}/rebuild-calls"
: > "${REBUILD_LOG}"
cat > "${TMP}/rebuild-trace.sh" <<'TRACE'
#!/usr/bin/env bash
echo called >> "${REBUILD_LOG}"
exit 0
TRACE
chmod +x "${TMP}/rebuild-trace.sh"
export REBUILD_SCRIPT="${TMP}/rebuild-trace.sh"
export ROUTE_SCRIPT="${ROUTE_MOCK}"
COMPOSE_FILE="${TMP}/docker-compose.yml"
export COMPOSE_FILE
if ensure_boot_run >/dev/null 2>&1; then
  fail "expected failure when module missing (load-only boot)"
fi
if [[ -s "${REBUILD_LOG}" ]]; then
  fail "boot path must not call rebuild (got: $(cat "${REBUILD_LOG}"))"
fi

echo "OK: test_ensure_boot_exit"
