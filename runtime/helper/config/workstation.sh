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
config_array BASE_USERS workstation.users || return 1
# shellcheck disable=SC2034 # read by runtime/scripts/users.sh
declare -ga DISPOSABLE_USERS=()
config_array DISPOSABLE_USERS workstation.disposable_users || return 1
