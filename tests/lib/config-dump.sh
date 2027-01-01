#!/usr/bin/env bash
# Dumps every resolved configuration value of the haku runtime in a stable,
# normalized format (one line per scalar or list element, with <root> instead
# of HAKU_ROOT). Used by tests/cases/test-config-golden.sh to verify that the
# config refactor changes no resolved value.

set -Eeuo pipefail

HAKU_ROOT="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.."
# shellcheck source=runtime/lib/load.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/lib/load.sh"

normalize_root() {
  local value="$1"
  printf '%s\n' "${value/#"$HAKU_ROOT"/<root>}"
}

normalize_home() {
  local value="$1"
  printf '%s\n' "${value/#"$USER_HOME"/<home>}"
}

printf 'KEY_ID=%s\n' "$KEY_ID"
printf 'FINGERPRINT=%s\n' "$FINGERPRINT"
printf 'KEY_URL=%s\n' "$KEY_URL"
printf 'OLD_KEY_ID=%s\n' "$OLD_KEY_ID"
printf 'OLD_FINGERPRINT=%s\n' "$OLD_FINGERPRINT"
printf 'META_REPO_URL=%s\n' "$META_REPO_URL"

printf 'ZROOT=%s\n' "$ZROOT"
printf 'STORAGE_BIN=%s\n' "$STORAGE_BIN"
printf 'STORAGE_OWNER=%s\n' "$STORAGE_OWNER"
printf 'STORAGE_GROUP=%s\n' "$STORAGE_GROUP"
printf 'STORAGE_MODE=%s\n' "$STORAGE_MODE"
printf 'STORAGE_MONITORING=%s\n' "$STORAGE_MONITORING"
for pkg in "${STORAGE_BASE_PACKAGES[@]}"; do
  printf 'STORAGE_BASE_PACKAGE=%s\n' "$pkg"
done
printf 'WORKSPACE_DIR=%s\n' "$WORKSPACE_DIR"
printf 'DEV_DIR=%s\n' "$DEV_DIR"
printf 'WORKSPACE_MANIFEST_FILE=%s\n' "$WORKSPACE_MANIFEST_FILE"
printf 'WORKSPACE_PJ_CLI=%s\n' "$WORKSPACE_PJ_CLI"
printf 'WORKSPACE_CLONE_SCRIPT=%s\n' "$WORKSPACE_CLONE_SCRIPT"
printf 'WORKSPACE_CODE_FILE=%s\n' "$WORKSPACE_CODE_FILE"
printf 'WORKSPACE_GITHUB_BASE_URL=%s\n' "$WORKSPACE_GITHUB_BASE_URL"
for entry in "${WORKSPACE_SYMLINKS[@]}"; do
  IFS=$'\t' read -r link_rel target_rel <<< "$entry"
  printf 'WORKSPACE_SYMLINK=%s -> %s\n' "$link_rel" "$target_rel"
done
printf 'PACMAN_CONF=%s\n' "$PACMAN_CONF"
printf 'PACMAN_D=%s\n' "$PACMAN_D"
printf 'PACMAN_REPO_NAME=%s\n' "$PACMAN_REPO_NAME"
printf 'PACMAN_REPO_SIG_LEVEL=%s\n' "$PACMAN_REPO_SIG_LEVEL"
printf 'PACMAN_DROPIN_FILE=%s\n' "$PACMAN_DROPIN_FILE"
printf 'PACMAN_DEV_FLAG_FILE=%s\n' "$PACMAN_DEV_FLAG_FILE"
for server in "${PACMAN_REPO_SERVERS[@]}"; do
  printf 'PACMAN_REPO_SERVER=%s\n' "$server"
done
printf 'PACMAN_HOOK_DIR=%s\n' "$(normalize_home "$PACMAN_HOOK_DIR")"
printf 'PACMAN_HOOK_FILE=%s\n' "$PACMAN_HOOK_FILE"
printf 'PACMAN_SYNC_DB=%s\n' "$PACMAN_SYNC_DB"
for pkg in "${PACMAN_IGNORE_PKGS[@]}"; do
  printf 'PACMAN_IGNORE_PKG=%s\n' "$pkg"
done
for anchor in "${PACMAN_INCLUDE_ANCHORS[@]}"; do
  printf 'PACMAN_INCLUDE_ANCHOR=%s\n' "$anchor"
done
printf 'SUDOERS_D=%s\n' "$SUDOERS_D"
printf 'TMP_ROOT=%s\n' "$TMP_ROOT"
printf 'PACKAGING_STATE_DIR=%s\n' "$(normalize_home "$PACKAGING_STATE_DIR")"
printf 'VENDORED_KEY=%s\n' "$(normalize_root "$VENDORED_KEY")"

printf 'DEFAULT_ROLE=%s\n' "$DEFAULT_ROLE"
printf 'ADMIN_GROUP=%s\n' "$ADMIN_GROUP"
printf 'WORKSTATION_HARDWARE=%s\n' "$WORKSTATION_HARDWARE_ENABLED"
printf 'WORKSTATION_AMNESIC=%s\n' "$WORKSTATION_AMNESIC_ENABLED"
printf 'WORKSTATION_SDDM=%s\n' "$WORKSTATION_SDDM_ENABLED"
for layer in 02 03 04 05 07; do
  printf 'CONVERGE_LAYER_%s=%s\n' "$layer" "$(config_get "converge.layer_$layer")"
done
printf 'CONVERGE_WALLPAPERS_DIR=%s\n' "$CONVERGE_WALLPAPERS_DIR"
printf 'CONVERGE_WALLPAPERS_REPO=%s\n' "$CONVERGE_WALLPAPERS_REPO"
printf 'CONVERGE_NVIMS_DIR=%s\n' "$CONVERGE_NVIMS_DIR"
printf 'CONVERGE_NVIMS_REPOS=%s\n' "${CONVERGE_NVIMS_REPOS[*]}"
printf 'CONVERGE_TIMERS=%s\n' "${CONVERGE_TIMERS[*]}"
printf 'CONVERGE_OBSOLETE_FORKHUB_CONFS=%s\n' "${CONVERGE_OBSOLETE_FORKHUB_CONFS[*]}"
printf 'BASE_USERS_COUNT=%d\n' "${#BASE_USERS[@]}"
for user in "${BASE_USERS[@]}"; do
  printf 'BASE_USER=%s\n' "$user"
done

printf 'FORKHUB_BIN=%s\n' "$FORKHUB_BIN"
printf 'FORKHUB_REPOS_DIR=%s\n' "$FORKHUB_REPOS_DIR"
for arg in "${FORKHUB_SYNC_ARGS[@]}"; do
  printf 'FORKHUB_SYNC_ARG=%s\n' "$arg"
done
printf 'FORKHUB_CHECK_FLAG=%s\n' "$FORKHUB_CHECK_FLAG"
printf 'SECRETS_UNLOCK_BIN=%s\n' "$SECRETS_UNLOCK_BIN"
printf 'WORKSTATION_CONVERGE_BIN=%s\n' "$WORKSTATION_CONVERGE_BIN"
for entry in "${DUO_CATALOG[@]}"; do
  IFS=$'\t' read -r pkg repo_url ref <<< "$entry"
  printf 'DUO=%s %s %s\n' "$pkg" "$repo_url" "$ref"
done
printf 'STACK_UPDATE_TIMER=%s\n' "$STACK_UPDATE_TIMER"

for pkg in "${BOOTSTRAP_PREREQ_PACKAGES[@]}"; do
  printf 'BOOTSTRAP_PREREQ=%s\n' "$pkg"
done
for tool in "${BOOTSTRAP_TOOLS[@]}"; do
  IFS=$'\t' read -r pkg repo_url bin ref <<< "$tool"
  printf 'BOOTSTRAP_TOOL=%s %s %s %s\n' "$pkg" "$repo_url" "$bin" "$ref"
done
printf 'BOOTSTRAP_GH_BIN=%s\n' "$BOOTSTRAP_GH_BIN"
printf 'BOOTSTRAP_GIT_SETUP_BIN=%s\n' "$BOOTSTRAP_GIT_SETUP_BIN"
printf 'BOOTSTRAP_GIT_SETUP_SUBCOMMAND=%s\n' "$BOOTSTRAP_GIT_SETUP_SUBCOMMAND"
printf 'BOOTSTRAP_TTY=%s\n' "$BOOTSTRAP_TTY"

printf 'SUBQ_SETUP_REPO_URL=%s\n' "$SUBQ_SETUP_REPO_URL"
printf 'SUBQ_SETUP_DIR=%s\n' "$SUBQ_SETUP_DIR"
printf 'SUBQ_SETUP_TARGET=%s\n' "$SUBQ_SETUP_TARGET"
printf 'SUBQ_SETUP_CHECK_SCRIPT=%s\n' "$SUBQ_SETUP_CHECK_SCRIPT"

printf 'OMARCHY_PREFLIGHT_ENABLED=%s\n' "$OMARCHY_PREFLIGHT_ENABLED"
printf 'OMARCHY_PREFLIGHT_USER=%s\n' "$OMARCHY_PREFLIGHT_USER"
printf 'OMARCHY_PREFLIGHT_UPDATE_COMMAND=%s\n' "$OMARCHY_PREFLIGHT_UPDATE_COMMAND"
printf 'OMARCHY_PREFLIGHT_LOGIN_BIN=%s\n' "$OMARCHY_PREFLIGHT_LOGIN_BIN"
for arg in "${OMARCHY_PREFLIGHT_LOGIN_ARGS[@]}"; do
  printf 'OMARCHY_PREFLIGHT_LOGIN_ARG=%s\n' "$arg"
done
printf 'OMARCHY_CONF=%s\n' "$OMARCHY_CONF"

secrets_bundle="$(config_path secrets.bundle "$HAKU_ROOT")"
printf 'SECRETS_BUNDLE=%s\n' "$(normalize_home "$secrets_bundle")"

printf 'SYNCHUB_BIN=%s\n' "$(config_get synchub.bin)"
printf 'SYNCHUB_CONFIG_FILE=%s\n' "$(config_get synchub.config_file)"
printf 'SYNCHUB_REMOTE_SECTION=%s\n' "$(config_get synchub.remote_section)"
declare -ga SYNCHUB_TIMERS=()
config_array SYNCHUB_TIMERS synchub.timers
for timer in "${SYNCHUB_TIMERS[@]}"; do
  printf 'SYNCHUB_TIMER=%s\n' "$timer"
done
declare -ga SYNCHUB_WATCHERS=()
config_array SYNCHUB_WATCHERS synchub.watchers
for watcher in "${SYNCHUB_WATCHERS[@]}"; do
  printf 'SYNCHUB_WATCHER=%s\n' "$watcher"
done
printf 'SYNCHUB_BTRFS_ATTACH_UNIT=%s\n' "$(config_get synchub.btrfs_attach_unit)"

declare -ga STORAGE_MONITORED_DIRS=()
config_array STORAGE_MONITORED_DIRS storage.monitored_dirs
for dir in "${STORAGE_MONITORED_DIRS[@]}"; do
  printf 'STORAGE_MONITORED_DIR=%s\n' "$dir"
done
declare -ga STORAGE_WATCHER_UNITS=()
config_array STORAGE_WATCHER_UNITS storage.watcher_units
for unit in "${STORAGE_WATCHER_UNITS[@]}"; do
  printf 'STORAGE_WATCHER_UNIT=%s\n' "$unit"
done
printf 'STORAGE_RCLONE_MOUNT_CLOUD_DIR=%s\n' "$(config_get storage.rclone_mount.cloud_dir)"
printf 'STORAGE_RCLONE_MOUNT_CONFIG_FILE=%s\n' "$(config_get storage.rclone_mount.config_file)"
printf 'STORAGE_RCLONE_MOUNT_REMOTE_SECTION=%s\n' "$(config_get storage.rclone_mount.remote_section)"
printf 'STORAGE_RCLONE_MOUNT_UNIT=%s\n' "$(config_get storage.rclone_mount.unit)"

printf 'DISPOSABLE_USERS_COUNT=%d\n' "${#DISPOSABLE_USERS[@]}"
for user in "${DISPOSABLE_USERS[@]}"; do
  printf 'DISPOSABLE_USER=%s\n' "$user"
done
for user in "${LINGER_USERS[@]}"; do
  printf 'LINGER_USER=%s\n' "$user"
done
for user in "${DISABLED_USERS[@]}"; do
  printf 'DISABLED_USER=%s\n' "$user"
done
