#!/usr/bin/env bash
# forkhub.yaml: how haku calls the forkhub duo. Its repos.d configs live in
# the installed package. FORKHUB_CONF_DIR is the same environment variable the
# forkhub binary reads, so both agree on one name.

set -Eeuo pipefail

# shellcheck disable=SC2034 # read by the modules that load the runtime
FORKHUB_BIN="$(config_get --env FORKHUB_BIN forkhub.bin)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
FORKHUB_REPOS_DIR="$(config_get --env FORKHUB_CONF_DIR forkhub.repos_dir)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
declare -ga FORKHUB_SYNC_ARGS=()
config_array FORKHUB_SYNC_ARGS forkhub.sync_args || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
FORKHUB_CHECK_FLAG="$(config_get forkhub.check_flag)" || return 1
