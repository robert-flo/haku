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
