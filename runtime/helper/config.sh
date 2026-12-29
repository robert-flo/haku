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

# Shared workspaces are full paths in the settings file. When the environment
# moves ZROOT and does not name the workspace, a workspace that lived under
# the configured ZROOT keeps that place under the new ZROOT.
workspace_path() {
  local env_name="$1"
  local path="$2"
  local configured=""
  local configured_zroot=""

  configured="$(setting "$path")" || return 1
  if [[ -n ${!env_name:-} ]]; then
    printf '%s\n' "${!env_name}"
    return 0
  fi

  if [[ $ZROOT_OVERRIDDEN != "true" ]]; then
    printf '%s\n' "$configured"
    return 0
  fi

  configured_zroot="$(setting runtime.paths.zroot)" || return 1
  if [[ $configured == "$configured_zroot"/* ]]; then
    printf '%s\n' "$ZROOT/${configured#"$configured_zroot"/}"
  else
    printf '%s\n' "$configured"
  fi
}

ZROOT_OVERRIDDEN=false
if [[ -n ${ZROOT:-} ]]; then
  ZROOT_OVERRIDDEN=true
fi

# System locations.
# shellcheck disable=SC2034 # read by the modules that load the runtime
ZROOT="$(configured_or_env ZROOT runtime.paths.zroot)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
PACMAN_CONF="$(configured_or_env PACMAN_CONF runtime.paths.pacman_conf)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
PACMAN_D="$(configured_or_env PACMAN_D runtime.paths.pacman_d)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
SUDOERS_D="$(configured_or_env SUDOERS_D runtime.paths.sudoers_d)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
FORKHUB_SYS_DIR="$(configured_or_env FORKHUB_CONF_DIR runtime.duos.forkhub_repos_dir)" || return 1

# shellcheck disable=SC2034 # read by the modules that load the runtime
WORKSPACE_DIR="$(workspace_path OMARCHY_WORKSPACE_DIR runtime.paths.workspace_dir)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
DEV_DIR="$(workspace_path DEV_DIR runtime.paths.dev_dir)" || return 1

# Installed duo commands. Chezmoi orchestrates them; their files are not
# copied into haku.
# shellcheck disable=SC2034 # read by the modules that load the runtime
FORKHUB_BIN="$(configured_or_env FORKHUB_BIN runtime.duos.forkhub_bin)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
FORKHUB_REPO_CONFS="$(configured_or_env FORKHUB_REPO_CONFS runtime.duos.forkhub_repos_dir)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
SECRETS_UNLOCK_BIN="$(configured_or_env SECRETS_UNLOCK_BIN runtime.duos.secrets_unlock_bin)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/sudoers.sh
WORKSTATION_CONVERGE_BIN="$(configured_or_env WORKSTATION_CONVERGE_BIN runtime.duos.workstation_converge_bin)" || return 1

# Duo packages installed from their Arch packaging repositories, in order.
# The repository of each one is runtime.duos.pkgbuild_repos.<package>.
# shellcheck disable=SC2034 # read by runtime/lib/duos.sh
declare -ga DUO_PACKAGES=()
duo_packages_text="$(setting_list runtime.duos.packages)" || return 1
if [[ -n $duo_packages_text ]]; then
  # shellcheck disable=SC2034 # read by runtime/lib/duos.sh
  mapfile -t DUO_PACKAGES <<< "$duo_packages_text"
fi
unset duo_packages_text

# Bootstrap prerequisites and GitHub CLI auth (stage 0.2a).
# Fixed domain values come only from runtime.json; binaries and the TTY path
# can be overridden from the environment for sandboxed tests.
# shellcheck disable=SC2034 # read by runtime/lib/bootstrap.sh
declare -ga BOOTSTRAP_PREREQ_PACKAGES=()
bootstrap_prereqs_text="$(setting_list runtime.bootstrap.prereq_packages)" || return 1
if [[ -n $bootstrap_prereqs_text ]]; then
  # shellcheck disable=SC2034 # read by runtime/lib/bootstrap.sh
  mapfile -t BOOTSTRAP_PREREQ_PACKAGES <<< "$bootstrap_prereqs_text"
fi
unset bootstrap_prereqs_text

# shellcheck disable=SC2034 # read by runtime/lib/bootstrap.sh
declare -ga BOOTSTRAP_TOOL_ORDER=()
bootstrap_tools_text="$(setting_list runtime.bootstrap.tool_order)" || return 1
if [[ -n $bootstrap_tools_text ]]; then
  # shellcheck disable=SC2034 # read by runtime/lib/bootstrap.sh
  mapfile -t BOOTSTRAP_TOOL_ORDER <<< "$bootstrap_tools_text"
fi
unset bootstrap_tools_text

# shellcheck disable=SC2034 # read by runtime/lib/bootstrap.sh
BOOTSTRAP_GH_BIN="$(configured_or_env BOOTSTRAP_GH_BIN runtime.bootstrap.gh_bin)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/bootstrap.sh
BOOTSTRAP_GIT_SETUP_BIN="$(configured_or_env BOOTSTRAP_GIT_SETUP_BIN runtime.bootstrap.git_setup_bin)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/bootstrap.sh
BOOTSTRAP_GIT_SETUP_SUBCOMMAND="$(setting runtime.bootstrap.git_setup_subcommand)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/bootstrap.sh
BOOTSTRAP_TTY="$(configured_or_env BOOTSTRAP_TTY runtime.bootstrap.tty_device)" || return 1

# Agent stack (stage 2). RF_SUBQ_SETUP_DIR is the same variable rf-stack-update
# reads, so both find haku-subq-setup in the same place.
# shellcheck disable=SC2034 # read by runtime/lib/stack.sh
STACK_UPDATE_TIMER="$(configured_or_env STACK_UPDATE_TIMER runtime.duos.stack_update_timer)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/stack.sh
SUBQ_SETUP_REPO_URL="$(configured_or_env SUBQ_SETUP_REPO_URL runtime.subq_setup.repo_url)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/stack.sh
SUBQ_SETUP_DIR="$(configured_or_env RF_SUBQ_SETUP_DIR runtime.subq_setup.dir)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/stack.sh
SUBQ_SETUP_TARGET="$(configured_or_env SUBQ_SETUP_TARGET runtime.subq_setup.make_target)" || return 1

# Omarchy preflight of make install: the Omarchy update runs as the dedicated
# Omarchy user, in a login context opened by login_bin with login_args.
# shellcheck disable=SC2034 # read by runtime/lib/preflight.sh
OMARCHY_PREFLIGHT_ENABLED="$(configured_or_env RF_OMARCHY_PREFLIGHT_ENABLED runtime.omarchy_preflight.enabled)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/preflight.sh
OMARCHY_PREFLIGHT_USER="$(configured_or_env RF_OMARCHY_USER runtime.omarchy_preflight.user)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/preflight.sh
OMARCHY_PREFLIGHT_UPDATE_COMMAND="$(configured_or_env RF_OMARCHY_UPDATE_COMMAND runtime.omarchy_preflight.update_command)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/preflight.sh
OMARCHY_PREFLIGHT_LOGIN_BIN="$(configured_or_env RF_OMARCHY_LOGIN_BIN runtime.omarchy_preflight.login_bin)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/preflight.sh
declare -ga OMARCHY_PREFLIGHT_LOGIN_ARGS=()
preflight_login_args_text="$(setting_list runtime.omarchy_preflight.login_args)" || return 1
if [[ -n $preflight_login_args_text ]]; then
  # shellcheck disable=SC2034 # read by runtime/lib/preflight.sh
  mapfile -t OMARCHY_PREFLIGHT_LOGIN_ARGS <<< "$preflight_login_args_text"
fi
unset preflight_login_args_text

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

# Temporary root used when TMPDIR is empty or /tmp. Read by configure_tmpdir.
# shellcheck disable=SC2034 # read by runtime/lib/tmpdir.sh
TMP_ROOT="$(configured_or_env RF_TMP_ROOT runtime.paths.tmp_root)" || return 1

# Base users and the administrator group come from the settings file.
# An empty user list is valid: the command then uses only the invoking user.
# shellcheck disable=SC2034 # read by the command module
ADMIN_GROUP="$(setting runtime.admin_group)" || return 1
# shellcheck disable=SC2034 # read by runtime/scripts/onboard.sh
declare -ga BASE_USERS=()
base_users_text="$(setting_list runtime.users)" || return 1
if [[ -n $base_users_text ]]; then
  # shellcheck disable=SC2034 # read by runtime/scripts/onboard.sh
  mapfile -t BASE_USERS <<< "$base_users_text"
fi
unset base_users_text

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
