#!/usr/bin/env bash
# google-dev.yaml: opt-in configuration for the google-dev duo.

set -Eeuo pipefail

# shellcheck disable=SC2034 # read by runtime/lib/google-dev.sh
GOOGLE_DEV_ENABLED="$(config_get google_dev.enabled)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/google-dev.sh
GOOGLE_DEV_BIN="$(config_path --env GOOGLE_DEV_BIN google_dev.bin "$HAKU_ROOT")" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/google-dev.sh
GOOGLE_DEV_JAVA="$(config_get google_dev.java)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/google-dev.sh
GOOGLE_DEV_SDK_ROOT="$(config_path google_dev.sdk_root "$HAKU_ROOT")" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/google-dev.sh
declare -ga GOOGLE_DEV_COMPONENTS=()
config_array GOOGLE_DEV_COMPONENTS google_dev.components || return 1
# shellcheck disable=SC2034 # read by runtime/lib/google-dev.sh
GOOGLE_DEV_CHROME_LINK="$(config_path google_dev.chrome_link "$HAKU_ROOT")" || return 1
