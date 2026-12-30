#!/usr/bin/env bash
# ssh-sync.yaml: opt-in SSH identity sync from the invoking admin user
# to an explicit list of trusted local accounts.

set -Eeuo pipefail

# shellcheck disable=SC2034 # read by runtime/lib/ssh-sync.sh
SSH_SYNC_ENABLED="$(config_get ssh_sync.enabled)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/ssh-sync.sh
declare -ga SSH_SYNC_USERS=()
config_array SSH_SYNC_USERS ssh_sync.users || return 1
# shellcheck disable=SC2034 # read by runtime/lib/ssh-sync.sh
declare -ga SSH_SYNC_FILES=()
config_array SSH_SYNC_FILES ssh_sync.files || return 1
