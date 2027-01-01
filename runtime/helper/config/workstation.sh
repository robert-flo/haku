#!/usr/bin/env bash
# workstation.yaml: users and sudoers, executed by the workstation-converge duo.
# The administrator is always the invoking user; it is not configured.

set -Eeuo pipefail

# shellcheck disable=SC2034 # read by chezmoi entry scripts
DEFAULT_ROLE="$(config_get --env HAKU_ROLE workstation.role)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/sudoers.sh
WORKSTATION_CONVERGE_BIN="$(config_get --env WORKSTATION_CONVERGE_BIN workstation.bin)" || return 1
# shellcheck disable=SC2034 # read by runtime/scripts/onboard.sh
ADMIN_GROUP="$(config_get workstation.admin_group)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/sudoers.sh
SUDOERS_D="$(config_get --env SUDOERS_D workstation.sudoers_dir)" || return 1
# shellcheck disable=SC2034 # read by runtime/scripts/onboard.sh and runtime/scripts/sudoers.sh
declare -ga BASE_USERS=()
if jq -e '.workstation | has("users")' <<< "$HAKU_CONFIG" > /dev/null 2>&1; then
  config_array BASE_USERS workstation.users || return 1
  mapfile -t BASE_USERS < <(config_profile_filter_legacy "${BASE_USERS[@]}")
else
  # shellcheck disable=SC2034 # read by runtime/scripts/onboard.sh and runtime/scripts/sudoers.sh
  mapfile -t BASE_USERS < <(config_profile_users base)
fi
# shellcheck disable=SC2034 # read by runtime/scripts/users.sh and runtime/lib/workstation-layer01.sh
declare -ga DISPOSABLE_USERS=()
if jq -e '.workstation | has("disposable_users")' <<< "$HAKU_CONFIG" > /dev/null 2>&1; then
  config_array DISPOSABLE_USERS workstation.disposable_users || return 1
  mapfile -t DISPOSABLE_USERS < <(config_profile_filter_legacy "${DISPOSABLE_USERS[@]}")
else
  # shellcheck disable=SC2034 # read by runtime/scripts/users.sh and runtime/lib/workstation-layer01.sh
  mapfile -t DISPOSABLE_USERS < <(config_profile_users disposable)
fi
# shellcheck disable=SC2034 # read by runtime/lib/users.sh
mapfile -t LINGER_USERS < <(config_profile_users linger)
# shellcheck disable=SC2034 # read by runtime/lib/install-profiles.sh
mapfile -t DISABLED_USERS < <(config_profile_users disabled)
# shellcheck disable=SC2034 # read by runtime/lib/workstation-layer01.sh
WORKSTATION_HARDWARE_ENABLED="$(config_get workstation.hardware)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/workstation-layer01.sh
WORKSTATION_AMNESIC_ENABLED="$(config_get workstation.amnesic)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/workstation-layer01.sh
WORKSTATION_SDDM_ENABLED="$(config_get workstation.sddm)" || return 1
