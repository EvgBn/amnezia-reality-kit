#!/usr/bin/env bash
# lib/versions.sh — resolve third-party component versions for the build.
#
# Policy: bootstrap-data.sh and rebuild-amneziawg.sh resolve each component fresh.
#   - If the component's *_RELEASE env var is set, use that tag.
#   - Otherwise, use the latest non-prerelease release tag from upstream.
#
# Resolution is done with plain git (`git ls-remote`) — no GitHub API token and
# no `jq` dependency. A resolved tag is always pinned down to its immutable
# commit SHA; the image is *tagged* with the human-readable release, but the
# source is *fetched* by SHA, so a moved tag cannot silently change a build.
# The deployed version is always visible afterwards as the image tag
# (e.g. `xray:v26.6.1`), so no separate lock file is kept.
#
# Source this file; do not execute it directly.

# ── Upstream repositories ──────────────────────────────────────────────────────
# These are consumed by bootstrap-data.sh, rebuild-amneziawg.sh, and tests.
# shellcheck disable=SC2034
readonly REPO_AWG_KMOD="https://github.com/amnezia-vpn/amneziawg-linux-kernel-module"
# shellcheck disable=SC2034
readonly REPO_AWG_TOOLS="https://github.com/amnezia-vpn/amneziawg-tools"
# shellcheck disable=SC2034
readonly REPO_XRAY="https://github.com/XTLS/Xray-core"
# shellcheck disable=SC2034
readonly REPO_DNSCRYPT="https://github.com/DNSCrypt/dnscrypt-proxy.git"
# shellcheck disable=SC2034
readonly REPO_TELEPROXY="ghcr.io/teleproxy/teleproxy"

# ── Tag resolution (plain git) ─────────────────────────────────────────────────

# latest_tag <repo> — print the newest non-prerelease tag, or nothing + return 1.
# Sorts tags by version descending and drops -rc/-alpha/-beta/-pre/-dev/-test.
latest_tag() {
  local repo="$1" tag
  tag="$(git ls-remote --tags --refs --sort=-v:refname "${repo}" 2>/dev/null \
    | awk -F/ '{print $NF}' \
    | grep -viE -- '-(rc|alpha|beta|pre|dev|test|snapshot)' \
    | head -n1)"
  [[ -n "${tag}" ]] || return 1
  printf '%s' "${tag}"
}

# tag_to_sha <repo> <tag> — resolve a tag to its commit SHA (peeled for
# annotated tags), or nothing + return 1.
tag_to_sha() {
  local repo="$1" tag="$2" sha
  sha="$(git ls-remote "${repo}" "refs/tags/${tag}^{}" 2>/dev/null | awk '{print $1}' | head -n1)"
  [[ -z "${sha}" ]] && sha="$(git ls-remote "${repo}" "refs/tags/${tag}" 2>/dev/null | awk '{print $1}' | head -n1)"
  [[ -n "${sha}" ]] || return 1
  printf '%s' "${sha}"
}

# valid_docker_tag <tag> — return 0 iff the tag is a legal Docker image tag
# (first char alnum/underscore, then alnum/_/./-, max 128). This also guarantees
# the tag is safe to use as a `sed` replacement (no `/` or metacharacters).
valid_docker_tag() {
  [[ "$1" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$ ]]
}

# resolve_ref <repo> <env_value>
#   Prints "<tag>\t<sha>": the env tag if set, else the latest upstream tag,
#   pinned to its commit SHA. Returns 1 if the tag or SHA cannot be resolved,
#   or if the tag is not a legal/safe Docker image tag.
resolve_ref() {
  local repo="$1" env_val="$2" tag sha
  if [[ -n "${env_val}" ]]; then
    tag="${env_val}"
  else
    tag="$(latest_tag "${repo}")" || return 1
  fi
  valid_docker_tag "${tag}" || return 1
  sha="$(tag_to_sha "${repo}" "${tag}")" || return 1
  printf '%s\t%s' "${tag}" "${sha}"
}


# ── AmneziaWG kernel-module pin (build/boot auto-paths) ───────────────────
# Image tag AMNEZIAWG_RELEASE ≠ kmod git tag. Auto paths must use a concrete
# AMNEZIAWG_KMOD_RELEASE (or legacy AMNEZIAWG_RELEASE if it is a concrete pin).
# "latest" / empty is interactive-only (ALLOW_AWG_KMOD_LATEST=1).

# Fill AMNEZIAWG_KMOD_RELEASE / AMNEZIAWG_RELEASE from ENV_FILE when unset
# (does not override CLI / systemd Environment=).
amneziawg_kmod_release_load_env() {
  local f="${1:-${ENV_FILE:-}}"
  local key line raw
  [[ -n "${f}" && -f "${f}" ]] || return 0
  for key in AMNEZIAWG_KMOD_RELEASE AMNEZIAWG_RELEASE; do
    if [[ -n "${!key:-}" ]]; then
      continue
    fi
    line="$(grep -E "^${key}=" "${f}" | tail -1 || true)"
    [[ -n "${line}" ]] || continue
    raw="${line#*=}"
    raw="${raw%$'\r'}"
    if [[ "${raw}" =~ ^\".*\"$ ]]; then
      raw="${raw:1:-1}"
    elif [[ "${raw}" =~ ^\'.*\'$ ]]; then
      raw="${raw:1:-1}"
    fi
    printf -v "${key}" '%s' "${raw}"
    export "${key}"
  done
}

# Normalize modinfo/version or git tag → comparable token (strip leading v, -NN build).
amneziawg_kmod_version_normalize() {
  local v="${1:-}"
  v="${v#v}"
  v="${v#V}"
  # drop trailing -NN build suffix from modinfo (e.g. 3.1.20261113-02)
  if [[ "${v}" =~ ^([0-9]+\.[0-9]+\.[0-9]+)-[0-9]+$ ]]; then
    v="${BASH_REMATCH[1]}"
  fi
  printf '%s' "${v}"
}

amneziawg_kmod_release_is_pin() {
  local v="${1:-}"
  [[ -n "${v}" ]] || return 1
  case "${v}" in
    latest|LATEST|Latest) return 1 ;;
  esac
  return 0
}

# Prints the effective kmod pin (KMOD_RELEASE, else AMNEZIAWG_RELEASE if pin).
amneziawg_kmod_release_effective() {
  local k="${AMNEZIAWG_KMOD_RELEASE:-}" a="${AMNEZIAWG_RELEASE:-}"
  if amneziawg_kmod_release_is_pin "${k}"; then
    printf '%s' "${k}"
    return 0
  fi
  if amneziawg_kmod_release_is_pin "${a}"; then
    printf '%s' "${a}"
    return 0
  fi
  return 1
}

# require_amneziawg_kmod_pin — fail unless a concrete pin is available.
# Set ALLOW_AWG_KMOD_LATEST=1 to permit empty→upstream latest (interactive only).
require_amneziawg_kmod_pin() {
  local eff
  if eff="$(amneziawg_kmod_release_effective)"; then
    printf '%s' "${eff}"
    return 0
  fi
  if [[ "${ALLOW_AWG_KMOD_LATEST:-0}" == "1" ]]; then
    return 0
  fi
  if declare -F log_error >/dev/null 2>&1; then
    log_error "AmneziaWG kmod pin required (auto path)."
    log_error "  Set AMNEZIAWG_KMOD_RELEASE=vX.Y.Z in .data/.env (concrete tag, not latest)."
    log_error "  Interactive one-shot: ALLOW_AWG_KMOD_LATEST=1 sudo ./scripts/maintenance/rebuild-amneziawg.sh"
  else
    echo "[versions] ERROR: AmneziaWG kmod pin required (set AMNEZIAWG_KMOD_RELEASE=vX.Y.Z)." >&2
  fi
  return 1
}
