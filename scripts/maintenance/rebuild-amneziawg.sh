#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# shellcheck source=../lib/paths.sh
source "${SCRIPT_DIR}/../lib/paths.sh"
# shellcheck source=../lib/common.sh
source "${SCRIPT_DIR}/../lib/common.sh"
# shellcheck source=../lib/versions.sh
source "${SCRIPT_DIR}/../lib/versions.sh"

usage() {
  cat <<USAGE
Usage: sudo $0 [--kver KERNEL_RELEASE] [--dry-run]

  Rebuild/install amneziawg.ko for a kernel (default: $(uname -r)).

  --kver KERNEL_RELEASE  Target kernel (e.g. 7.0.0-38-generic). When different
                         from the running kernel, does not unload/modprobe and
                         allows the AWG container to stay up.
  --dry-run              Resolve pin, check headers tree, print plan; no build.

Pin: AMNEZIAWG_KMOD_RELEASE in .data/.env (concrete tag). Interactive latest:
  ALLOW_AWG_KMOD_LATEST=1 sudo $0
USAGE
}

TARGET_KVER=""
DRY_RUN=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --kver)
      [[ -n "${2:-}" ]] || { log_error "--kver requires KERNEL_RELEASE"; exit 1; }
      TARGET_KVER="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      log_error "Unknown argument: $1"
      usage >&2
      exit 1
      ;;
  esac
done

if [[ "${EUID}" -ne 0 ]]; then
  log_error "Run as root: sudo $0"
  exit 1
fi

if ! command -v docker &>/dev/null; then
  log_error "Docker is not installed."
  exit 1
fi

if [[ ! -f /etc/os-release ]]; then
  log_error "Cannot detect OS — /etc/os-release not found."
  exit 1
fi

# shellcheck source=/dev/null
source /etc/os-release

if [[ "${ID}" != "ubuntu" ]]; then
  log_error "Unsupported OS: ${ID}. Only Ubuntu is supported."
  exit 1
fi

UBUNTU_VERSION="${VERSION_ID}"
UBUNTU_CODENAME="${VERSION_CODENAME:-}"
if [[ -z "${UBUNTU_CODENAME}" ]]; then
  log_error "VERSION_CODENAME missing from /etc/os-release. Set UBUNTU_CODENAME explicitly and re-run."
  exit 1
fi
RUNNING_KERNEL="$(uname -r)"
KERNEL_VERSION="${TARGET_KVER:-${RUNNING_KERNEL}}"
TARGET_IS_RUNNING=0
if [[ "${KERNEL_VERSION}" == "${RUNNING_KERNEL}" ]]; then
  TARGET_IS_RUNNING=1
fi


# Override the APT mirror used inside the builder container by exporting
# APT_MIRROR / APT_SECURITY_MIRROR before invoking this script.
APT_MIRROR="${APT_MIRROR:-http://mirrors.edge.kernel.org/ubuntu}"
APT_SECURITY_MIRROR="${APT_SECURITY_MIRROR:-http://security.ubuntu.com/ubuntu}"

# Kmod pin SSOT: AMNEZIAWG_KMOD_RELEASE (preferred) or concrete AMNEZIAWG_RELEASE.
# Auto paths must not use empty/latest unless ALLOW_AWG_KMOD_LATEST=1 (interactive).
amneziawg_kmod_release_load_env "${ENV_FILE}"
KMOD_PIN=""
if ! KMOD_PIN="$(require_amneziawg_kmod_pin)"; then
  exit 1
fi
# Empty KMOD_PIN here only when ALLOW_AWG_KMOD_LATEST=1 → resolve_ref picks upstream latest.
if ! AWG_KMOD_RESOLVED="$(resolve_ref "${REPO_AWG_KMOD}" "${KMOD_PIN}")"; then
  log_error "Could not resolve AmneziaWG kernel-module release '${KMOD_PIN:-latest}' (network or unknown tag)."
  log_error "  Pin: AMNEZIAWG_KMOD_RELEASE=vX.Y.Z in .data/.env"
  exit 1
fi
AWG_KMOD_TAG="${AWG_KMOD_RESOLVED%%$'\t'*}"
AWG_KMOD_SHA="${AWG_KMOD_RESOLVED##*$'\t'}"

KMOD_DIR="/lib/modules/${KERNEL_VERSION}/extra"
# Keep backups outside /lib/modules so depmod never has to consider them.
BACKUP_DIR="/var/backups/amneziawg-kmod/${KERNEL_VERSION}"
MODULE_PATH="${KMOD_DIR}/amneziawg.ko"
IMAGE_NAME="amneziawg-kmod-builder:${KERNEL_VERSION}"
BUILD_CTX="$(mktemp -d)"
CID=""

# Host install target must exist (headers themselves are fetched inside the builder).
if [[ ! -d "/lib/modules/${KERNEL_VERSION}" ]]; then
  log_error "No /lib/modules/${KERNEL_VERSION} — install that kernel (linux-image) first."
  log_error "  Running kernel: ${RUNNING_KERNEL}"
  exit 1
fi

cleanup() {
  rm -rf "${BUILD_CTX}"
  if [[ -n "${CID}" ]]; then
    docker rm "${CID}" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

# Persist module loading across host reboots; without this the container
# cannot recover after a reboot because it has no CAP_SYS_MODULE. Idempotent
# and independent of which module ends up loaded, so it is safe to call from
# both the normal success path and the rollback-success path.
persist_module_autoload() {
  if [[ ! -f /etc/modules-load.d/amneziawg.conf ]]; then
    echo amneziawg > /etc/modules-load.d/amneziawg.conf
    log_info "Persisted module autoload: /etc/modules-load.d/amneziawg.conf"
  fi
}

log_info "Ubuntu version: ${UBUNTU_VERSION}"
log_info "Ubuntu codename: ${UBUNTU_CODENAME}"
log_info "Target kernel: ${KERNEL_VERSION} (running: ${RUNNING_KERNEL})"
log_info "Module path: ${MODULE_PATH}"
log_info "Module release: ${AWG_KMOD_TAG} (${AWG_KMOD_SHA})"

# Soft guard: only when swapping the *running* kernel's module under a live
# AWG container. Cross-kernel prebuild (--kver ≠ uname -r) is safe.
CONTAINER_UP=0
if docker ps --format '{{.Names}}' | grep -qx "${AWG_CONTAINER}"; then
  CONTAINER_UP=1
fi
CONTAINER_BLOCKS=0
if [[ "${TARGET_IS_RUNNING}" -eq 1 && "${CONTAINER_UP}" -eq 1 ]]; then
  CONTAINER_BLOCKS=1
fi

if [[ "${DRY_RUN}" -eq 1 ]]; then
  log_info "DRY-RUN plan:"
  log_info "  target_kver=${KERNEL_VERSION} running=${RUNNING_KERNEL} target_is_running=${TARGET_IS_RUNNING}"
  log_info "  pin=${AWG_KMOD_TAG} sha=${AWG_KMOD_SHA}"
  log_info "  module_path=${MODULE_PATH}"
  log_info "  container_up=${CONTAINER_UP} container_blocks=${CONTAINER_BLOCKS}"
  log_info "  load_after_install=$([ "${TARGET_IS_RUNNING}" -eq 1 ] && echo yes || echo no)"
  exit 0
fi

if [[ "${CONTAINER_BLOCKS}" -eq 1 ]]; then
  log_error "Container '${AWG_CONTAINER}' is running (target=running kernel). Stop it first:"
  if [[ -f "${COMPOSE_FILE}" ]]; then
    log_error "  docker compose -f ${COMPOSE_FILE} stop ${AWG_SERVICE}"
  else
    log_error "  docker stop ${AWG_CONTAINER}"
  fi
  log_error "  Or build for another kernel: sudo $0 --kver <other>"
  exit 1
fi

if [[ "${TARGET_IS_RUNNING}" -eq 1 ]]; then
  log_info "Checking if amneziawg module is currently loaded..."
  if grep -q '^amneziawg ' /proc/modules; then
    log_info "amneziawg is loaded. Trying to unload it..."
    if ! modprobe -r amneziawg; then
      log_error "Failed to unload amneziawg module."
      log_error "Stop AmneziaWG/WireGuard interfaces or containers first, then retry."
      log_error ""
      log_error "Examples:"
      if [[ -f "${COMPOSE_FILE}" ]]; then
        log_error "  docker compose -f ${COMPOSE_FILE} stop ${AWG_SERVICE}"
      else
        log_error "  docker stop ${AWG_CONTAINER}"
      fi
      log_error "  ip link delete awg0"
      exit 1
    fi
  else
    log_info "amneziawg module is not loaded."
  fi
else
  log_info "Target kernel ${KERNEL_VERSION} ≠ running ${RUNNING_KERNEL} — skip unload."
fi

mkdir -p "${KMOD_DIR}" "${BACKUP_DIR}"

BACKUP_PATH=""
if [[ -f "${MODULE_PATH}" ]]; then
  BACKUP_PATH="${BACKUP_DIR}/amneziawg.ko.$(date +%Y%m%d-%H%M%S)"
  log_info "Backing up existing module:"
  log_info "  ${MODULE_PATH}"
  log_info "  -> ${BACKUP_PATH}"
  # Atomic backup: copy to .partial, then rename. Avoids a half-written
  # backup being picked up as "newest" by the rotation step below.
  cp -a "${MODULE_PATH}" "${BACKUP_PATH}.partial"
  mv -f "${BACKUP_PATH}.partial" "${BACKUP_PATH}"

  # Keep the 3 most recent backups; drop the rest. Filename has only digits
  # and `-`, so word-splitting from `ls` is safe here.
  # shellcheck disable=SC2012
  ls -1t "${BACKUP_DIR}"/amneziawg.ko.* 2>/dev/null | tail -n +4 | xargs -r rm -f
fi

log_info "Creating Docker build context..."

cat > "${BUILD_CTX}/Dockerfile" <<EOF
FROM ubuntu:${UBUNTU_VERSION}

RUN rm -f /etc/apt/sources.list.d/ubuntu.sources && \\
cat > /etc/apt/sources.list.d/ubuntu.sources <<APT_SOURCES
Types: deb
URIs: ${APT_MIRROR}
Suites: ${UBUNTU_CODENAME} ${UBUNTU_CODENAME}-updates ${UBUNTU_CODENAME}-backports
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Types: deb
URIs: ${APT_SECURITY_MIRROR}
Suites: ${UBUNTU_CODENAME}-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
APT_SOURCES

RUN apt-get clean && \\
    apt-get update && \\
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \\
      ca-certificates \\
      git \\
      make \\
      gcc \\
      kmod \\
      linux-headers-${KERNEL_VERSION} && \\
    update-ca-certificates && \\
    rm -rf /var/lib/apt/lists/*

RUN git init /src/awg-module && \\
    git -C /src/awg-module remote add origin https://github.com/amnezia-vpn/amneziawg-linux-kernel-module && \\
    git -C /src/awg-module fetch --depth 1 origin ${AWG_KMOD_SHA} && \\
    git -C /src/awg-module checkout --detach FETCH_HEAD

WORKDIR /src/awg-module/src

RUN make -C /lib/modules/${KERNEL_VERSION}/build M=\$(pwd) modules
EOF

log_info "Building kernel module inside Docker..."
docker build --no-cache -t "${IMAGE_NAME}" "${BUILD_CTX}"

log_info "Extracting amneziawg.ko from builder image..."

CID="$(docker create "${IMAGE_NAME}")"

# Atomic install: write to a sibling staging file, sanity-check, then rename.
# Avoids leaving a corrupt .ko in place if `docker cp` is interrupted mid-stream.
# The suffix must remain `.ko` because kmod's modinfo selects path-vs-module-name
# by extension; a name like `amneziawg.ko.new` ends in `.new` and gets looked up
# as a module name instead, falsely failing the sanity check below.
NEW_PATH="${KMOD_DIR}/amneziawg.new.ko"
docker cp "${CID}:/src/awg-module/src/amneziawg.ko" "${NEW_PATH}"

# Drop the builder container immediately so docker rmi below succeeds without
# warnings; the trap still runs but turns into a harmless no-op.
docker rm "${CID}" >/dev/null
CID=""

if [[ ! -s "${NEW_PATH}" ]]; then
  rm -f "${NEW_PATH}"
  log_error "Extracted amneziawg.ko is empty — aborting."
  exit 1
fi
if ! modinfo "${NEW_PATH}" >/dev/null 2>&1; then
  rm -f "${NEW_PATH}"
  log_error "Extracted amneziawg.ko fails modinfo — aborting."
  exit 1
fi
chmod 0644 "${NEW_PATH}"
mv -f "${NEW_PATH}" "${MODULE_PATH}"

log_info "Running depmod..."
depmod -a "${KERNEL_VERSION}"

if [[ "${TARGET_IS_RUNNING}" -eq 1 ]]; then
  log_info "Loading rebuilt amneziawg module..."
  if ! modprobe amneziawg; then
    log_error "modprobe amneziawg failed — the new module is on disk but not loaded."
    if [[ -n "${BACKUP_PATH}" && -f "${BACKUP_PATH}" ]]; then
      # Verify the backup matches the running kernel before restoring. A backup
      # built for a previous kernel would also fail to load, leaving the
      # operator no better off than before the rollback.
      BACKUP_VERMAGIC="$(modinfo -F vermagic "${BACKUP_PATH}" 2>/dev/null | awk '{print $1}')"
      if [[ "${BACKUP_VERMAGIC}" != "${KERNEL_VERSION}" ]]; then
        log_error "Refusing to roll back: backup vermagic '${BACKUP_VERMAGIC}' does not match running kernel '${KERNEL_VERSION}'."
        log_error "  Backup: ${BACKUP_PATH}"
        log_error "  Restore manually only if you understand the mismatch."
        exit 1
      fi
      log_warn "Rolling back to previous module: ${BACKUP_PATH}"
      cp -a "${BACKUP_PATH}" "${MODULE_PATH}"
      depmod -a "${KERNEL_VERSION}"
      if modprobe amneziawg; then
        log_warn "Previous module restored and loaded successfully."
        # The rolled-back module is loaded and valid for this kernel; persist
        # autoload so a reboot before the next rebuild does not crash-loop the
        # capability-less container.
        persist_module_autoload
      else
        log_error "Rollback also failed — manual intervention required."
        log_error "  Previous module backups: ${BACKUP_DIR}/"
      fi
    else
      log_error "No backup available for rollback (this was the first install)."
    fi
    exit 1
  fi
  persist_module_autoload
else
  log_info "Installed amneziawg.ko for ${KERNEL_VERSION} (not loaded; running=${RUNNING_KERNEL})."
  # Autoload conf is for the next boot into whatever kernel is current then;
  # safe and idempotent.
  persist_module_autoload
fi

log_info "Cleaning Docker image..."
docker rmi "${IMAGE_NAME}" >/dev/null || log_warn "Could not remove builder image ${IMAGE_NAME}"

log_info "Done."
echo
# `sed` reads the full stream, so we never SIGPIPE modinfo (`modinfo | head`
# would, and with `pipefail` that aborts the script after a successful build).
# Read by file path, not name, so we report what we just installed even if a
# higher-priority directory (e.g. updates/) shadows the module name.
modinfo "${MODULE_PATH}" | sed -n '1,30p'
