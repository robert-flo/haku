#!/usr/bin/env bash
# storage.yaml: the shared roots and base packages managed with the shared_dir duo.
set -Eeuo pipefail

# shellcheck disable=SC2034 # read by the modules that load the runtime
ZROOT="$(config_get --env ZROOT storage.zroot)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/tmpdir.sh
TMP_ROOT="$(config_get --env RF_TMP_ROOT storage.tmp_root)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/packaging.sh
PACKAGING_STATE_DIR="$(config_path --env PACKAGING_STATE_DIR storage.packaging_state_dir "$HAKU_ROOT")" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/storage.sh
STORAGE_BIN="$(config_get --env STORAGE_BIN storage.bin)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/storage.sh
STORAGE_OWNER="$(config_get --env STORAGE_OWNER storage.owner)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/storage.sh
STORAGE_GROUP="$(config_get --env STORAGE_GROUP storage.group)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/storage.sh
STORAGE_MODE="$(config_get --env STORAGE_MODE storage.mode)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/storage.sh
STORAGE_MONITORING="$(config_get --env STORAGE_MONITORING storage.monitoring)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/storage.sh
declare -ga STORAGE_BASE_PACKAGES=()
config_array STORAGE_BASE_PACKAGES storage.base_packages || return 1
