#!/usr/bin/env bash
# Runtime configuration. System paths come from the editable settings file.
# Every one of them can be overridden from the environment, so tests and
# containers point the runtime at a sandbox instead of the real machine.
# The run state starts clean on every load; later stages set it from their
# own flags.

set -Eeuo pipefail

# configured_or_env <environment variable name> <jq path>
# The environment wins when it is set and not empty; otherwise the settings
# file supplies the value. A missing setting aborts.
configured_or_env() {
  local env_name="$1"
  local path="$2"
  local configured=""

  # The settings file is required even when the environment overrides the
  # value, so a missing setting always aborts.
  configured="$(setting "$path")" || return 1
  if [[ -n ${!env_name:-} ]]; then
    printf '%s\n' "${!env_name}"
  else
    printf '%s\n' "$configured"
  fi
}

# System locations.
# shellcheck disable=SC2034 # read by the modules that load the runtime
PACMAN_CONF="$(configured_or_env PACMAN_CONF runtime.paths.pacman_conf)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
PACMAN_D="$(configured_or_env PACMAN_D runtime.paths.pacman_d)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
FORKHUB_SYS_DIR="$(configured_or_env FORKHUB_CONF_DIR runtime.duos.forkhub_repos_dir)" || return 1

# Installed duo commands. Chezmoi orchestrates them; their files are not
# copied into haku.
# shellcheck disable=SC2034 # read by the modules that load the runtime
FORKHUB_BIN="$(configured_or_env FORKHUB_BIN runtime.duos.forkhub_bin)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
FORKHUB_REPO_CONFS="$(configured_or_env FORKHUB_REPO_CONFS runtime.duos.forkhub_repos_dir)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
SECRETS_UNLOCK_BIN="$(configured_or_env SECRETS_UNLOCK_BIN runtime.duos.secrets_unlock_bin)" || return 1

# Vendored public signing key. The settings file stores a path relative to
# the repository root; an absolute path is used as written. The environment
# may override it, like the other path settings. A missing key aborts.
vendored_key_path() {
  local configured=""
  local chosen=""

  configured="$(setting runtime.paths.vendored_key)" || return 1
  chosen="$configured"
  if [[ -n ${VENDORED_KEY:-} ]]; then
    chosen="$VENDORED_KEY"
  fi
  if [[ $chosen != /* ]]; then
    chosen="$HAKU_ROOT/$chosen"
  fi
  if [[ ! -f $chosen ]]; then
    log_err "The vendored public key $chosen does not exist."
    return 1
  fi
  printf '%s\n' "$chosen"
}

# shellcheck disable=SC2034 # read by the modules that load the runtime
VENDORED_KEY="$(vendored_key_path)" || return 1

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
