#!/usr/bin/env bash
# synchub.yaml: declarative timer auto-enable configuration for the synchub duo.

set -Eeuo pipefail

# shellcheck disable=SC2034 # read by runtime/lib/synchub.sh
SYNCHUB_CONFIG_FILE="$(config_path --env SYNCHUB_CONFIG_FILE synchub.config_file "$HAKU_ROOT")" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/synchub.sh
SYNCHUB_REMOTE_SECTION="$(config_get --env SYNCHUB_REMOTE_SECTION synchub.remote_section)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/synchub.sh
declare -ga SYNCHUB_TIMERS=()
config_array SYNCHUB_TIMERS synchub.timers || return 1
