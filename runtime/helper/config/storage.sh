#!/usr/bin/env bash
# storage.yaml: the shared roots that the shared_dir duo creates.
set -Eeuo pipefail

# shellcheck disable=SC2034 # read by the modules that load the runtime
ZROOT="$(config_get --env ZROOT storage.zroot)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/tmpdir.sh
TMP_ROOT="$(config_get --env RF_TMP_ROOT storage.tmp_root)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/packaging.sh
PACKAGING_STATE_DIR="$(config_path --env PACKAGING_STATE_DIR storage.packaging_state_dir "$HAKU_ROOT")" || return 1
