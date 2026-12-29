#!/usr/bin/env bash
# Dumps every resolved configuration value of the haku runtime in a stable,
# normalized format (one line per scalar or list element, with <root> instead
# of HAKU_ROOT). Used by tests/cases/test-config-golden.sh to verify that the
# config refactor changes no resolved value.

set -Eeuo pipefail

HAKU_ROOT="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.."
# shellcheck source=runtime/lib/load.sh
source "$HAKU_ROOT/runtime/lib/load.sh"

normalize_root() {
  local value="$1"
  printf '%s\n' "${value/#"$HAKU_ROOT"/<root>}"
}

rf_dotfiles_dir="$(configured_or_env RF_DOTFILES_DIR runtime.paths.rf_dotfiles_dir)"

printf 'KEY_ID=%s\n' "$KEY_ID"
printf 'FINGERPRINT=%s\n' "$FINGERPRINT"
printf 'KEY_URL=%s\n' "$KEY_URL"
printf 'OLD_KEY_ID=%s\n' "$OLD_KEY_ID"
printf 'OLD_FINGERPRINT=%s\n' "$OLD_FINGERPRINT"
printf 'META_REPO_URL=%s\n' "$META_REPO_URL"

printf 'ZROOT=%s\n' "$ZROOT"
printf 'WORKSPACE_DIR=%s\n' "$WORKSPACE_DIR"
printf 'DEV_DIR=%s\n' "$DEV_DIR"
printf 'RF_DOTFILES_DIR=%s\n' "$rf_dotfiles_dir"
printf 'PACMAN_CONF=%s\n' "$PACMAN_CONF"
printf 'PACMAN_D=%s\n' "$PACMAN_D"
printf 'SUDOERS_D=%s\n' "$SUDOERS_D"
printf 'TMP_ROOT=%s\n' "$TMP_ROOT"
printf 'VENDORED_KEY=%s\n' "$(normalize_root "$VENDORED_KEY")"

printf 'ADMIN_GROUP=%s\n' "$ADMIN_GROUP"
printf 'BASE_USERS_COUNT=%d\n' "${#BASE_USERS[@]}"
for user in "${BASE_USERS[@]}"; do
  printf 'BASE_USER=%s\n' "$user"
done

printf 'FORKHUB_BIN=%s\n' "$FORKHUB_BIN"
printf 'FORKHUB_SYS_DIR=%s\n' "$FORKHUB_SYS_DIR"
printf 'FORKHUB_REPO_CONFS=%s\n' "$FORKHUB_REPO_CONFS"
printf 'SECRETS_UNLOCK_BIN=%s\n' "$SECRETS_UNLOCK_BIN"
printf 'WORKSTATION_CONVERGE_BIN=%s\n' "$WORKSTATION_CONVERGE_BIN"
for pkg in "${DUO_PACKAGES[@]}"; do
  repo_url="$(setting "runtime.duos.pkgbuild_repos.$pkg")"
  printf 'DUO=%s %s\n' "$pkg" "$repo_url"
done
printf 'STACK_UPDATE_TIMER=%s\n' "$STACK_UPDATE_TIMER"

for pkg in "${BOOTSTRAP_PREREQ_PACKAGES[@]}"; do
  printf 'BOOTSTRAP_PREREQ=%s\n' "$pkg"
done
for tool in "${BOOTSTRAP_TOOL_ORDER[@]}"; do
  pkg="$(setting "runtime.bootstrap.tools.${tool}.package")"
  repo_url="$(setting "runtime.bootstrap.tools.${tool}.repo_url")"
  bin="$(setting "runtime.bootstrap.tools.${tool}.binary")"
  printf 'BOOTSTRAP_TOOL=%s %s %s\n' "$pkg" "$repo_url" "$bin"
done
printf 'BOOTSTRAP_GH_BIN=%s\n' "$BOOTSTRAP_GH_BIN"
printf 'BOOTSTRAP_GIT_SETUP_BIN=%s\n' "$BOOTSTRAP_GIT_SETUP_BIN"
printf 'BOOTSTRAP_GIT_SETUP_SUBCOMMAND=%s\n' "$BOOTSTRAP_GIT_SETUP_SUBCOMMAND"
printf 'BOOTSTRAP_TTY=%s\n' "$BOOTSTRAP_TTY"

printf 'SUBQ_SETUP_REPO_URL=%s\n' "$SUBQ_SETUP_REPO_URL"
printf 'SUBQ_SETUP_DIR=%s\n' "$SUBQ_SETUP_DIR"
printf 'SUBQ_SETUP_TARGET=%s\n' "$SUBQ_SETUP_TARGET"

printf 'OMARCHY_PREFLIGHT_ENABLED=%s\n' "$OMARCHY_PREFLIGHT_ENABLED"
printf 'OMARCHY_PREFLIGHT_USER=%s\n' "$OMARCHY_PREFLIGHT_USER"
printf 'OMARCHY_PREFLIGHT_UPDATE_COMMAND=%s\n' "$OMARCHY_PREFLIGHT_UPDATE_COMMAND"
printf 'OMARCHY_PREFLIGHT_LOGIN_BIN=%s\n' "$OMARCHY_PREFLIGHT_LOGIN_BIN"
for arg in "${OMARCHY_PREFLIGHT_LOGIN_ARGS[@]}"; do
  printf 'OMARCHY_PREFLIGHT_LOGIN_ARG=%s\n' "$arg"
done
