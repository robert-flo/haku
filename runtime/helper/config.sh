#!/usr/bin/env bash
# Runtime configuration. Every system path can be overridden from the
# environment, so tests and containers point the runtime at a sandbox instead
# of the real machine. The run state starts clean on every load; later stages
# set it from their own flags.

set -Eeuo pipefail

# System locations.
# shellcheck disable=SC2034 # read by the modules that load the runtime
declare -g \
  ZROOT="${ZROOT:-/z}" \
  PACMAN_CONF="${PACMAN_CONF:-/etc/pacman.conf}" \
  PACMAN_D="${PACMAN_D:-/etc/pacman.d}" \
  SUDOERS_D="${SUDOERS_D:-/etc/sudoers.d}" \
  FORKHUB_SYS_DIR="${FORKHUB_CONF_DIR:-/etc/forkhub/repos.d}"

# Shared workspaces, under ZROOT unless the environment says otherwise.
# shellcheck disable=SC2034 # read by the modules that load the runtime
declare -g \
  WORKSPACE_DIR="${OMARCHY_WORKSPACE_DIR:-$ZROOT/pj-omarchy}" \
  DEV_DIR="${DEV_DIR:-$ZROOT/fo-omarchy}"

# Run state. SKIP_FORK_SYNC keeps its environment switch; the rest is reset.
# shellcheck disable=SC2034 # read by the modules that load the runtime
declare -g \
  SKIP_FORK_SYNC="${SKIP_FORK_SYNC:-false}" \
  ROLE="" \
  DRY_RUN=false \
  FULL_CONVERGENCE=false \
  ONLY_USER="" \
  CHANGES=0 \
  PACMAN_CONFIG_CHANGED=false

# shellcheck disable=SC2034 # read by the modules that load the runtime
declare -ga EXTRA_USERS=() CLEANUP_FILES=()
