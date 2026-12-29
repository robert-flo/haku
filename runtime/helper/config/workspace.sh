#!/usr/bin/env bash
# workspace.yaml: development workspace of the PADRE role.
set -Eeuo pipefail

# shellcheck disable=SC2034 # read by the modules that load the runtime
META_REPO_URL="$(config_get workspace.meta_repo)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
readonly META_REPO_URL
# shellcheck disable=SC2034 # read by the modules that load the runtime
WORKSPACE_DIR="$(config_path --env OMARCHY_WORKSPACE_DIR workspace.dir "$ZROOT")" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
DEV_DIR="$(config_path --env DEV_DIR workspace.dev_dir "$ZROOT")" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/workspace.sh
WORKSPACE_MANIFEST_FILE="$(config_get workspace.manifest_file)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/workspace.sh
WORKSPACE_PJ_CLI="$(config_get workspace.pj_cli)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/workspace.sh
WORKSPACE_CLONE_SCRIPT="$(config_get workspace.clone_fallback_script)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/workspace.sh
WORKSPACE_CODE_FILE="$(config_get workspace.code_workspace_file)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/workspace.sh
WORKSPACE_GITHUB_BASE_URL="$(config_get workspace.github_base_url)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/workspace-links.sh
declare -ga WORKSPACE_SYMLINKS=()
config_array WORKSPACE_SYMLINKS workspace.symlinks link target || return 1
