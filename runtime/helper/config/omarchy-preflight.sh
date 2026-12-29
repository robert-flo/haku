#!/usr/bin/env bash
# omarchy-preflight.yaml: preflight of make install; the Omarchy update runs as
# the dedicated Omarchy user, in a login context opened by login_bin with
# login_args.

set -Eeuo pipefail

# shellcheck disable=SC2034 # read by runtime/lib/preflight.sh
OMARCHY_PREFLIGHT_ENABLED="$(config_get --env RF_OMARCHY_PREFLIGHT_ENABLED omarchy_preflight.enabled)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/preflight.sh
OMARCHY_PREFLIGHT_USER="$(config_get --env RF_OMARCHY_USER omarchy_preflight.user)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/preflight.sh
OMARCHY_PREFLIGHT_UPDATE_COMMAND="$(config_get --env RF_OMARCHY_UPDATE_COMMAND omarchy_preflight.update_command)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/preflight.sh
OMARCHY_PREFLIGHT_LOGIN_BIN="$(config_get --env RF_OMARCHY_LOGIN_BIN omarchy_preflight.login_bin)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/preflight.sh
declare -ga OMARCHY_PREFLIGHT_LOGIN_ARGS=()
config_array OMARCHY_PREFLIGHT_LOGIN_ARGS omarchy_preflight.login_args || return 1
# shellcheck disable=SC2034 # read by runtime/lib/omarchy-dev-link.sh
OMARCHY_CONF="$(config_get --env OMARCHY_CONF omarchy_preflight.omarchy_conf)" || return 1
