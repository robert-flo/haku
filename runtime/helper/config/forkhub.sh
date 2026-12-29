#!/usr/bin/env bash
# forkhub.yaml: how haku calls the forkhub duo. Its repos.d configs live in
# the installed package.

set -Eeuo pipefail

# shellcheck disable=SC2034 # read by the modules that load the runtime
FORKHUB_BIN="$(config_get --env FORKHUB_BIN forkhub.bin)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
FORKHUB_REPOS_DIR="$(config_get --env FORKHUB_REPOS_DIR forkhub.repos_dir)" || return 1
