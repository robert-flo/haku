#!/usr/bin/env bash
# stack.yaml: stage 2, the agent stack (rf-stack-update timer and
# haku-subq-setup install). RF_SUBQ_SETUP_DIR is the same variable
# rf-stack-update reads, so both find haku-subq-setup in the same place.

set -Eeuo pipefail

# shellcheck disable=SC2034 # read by runtime/lib/stack.sh
STACK_UPDATE_TIMER="$(config_get --env STACK_UPDATE_TIMER stack.update_timer)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/stack.sh
SUBQ_SETUP_REPO_URL="$(config_get --env SUBQ_SETUP_REPO_URL stack.subq_setup.repo)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/stack.sh
SUBQ_SETUP_DIR="$(config_get --env RF_SUBQ_SETUP_DIR stack.subq_setup.dir)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/stack.sh
SUBQ_SETUP_TARGET="$(config_get --env SUBQ_SETUP_TARGET stack.subq_setup.make_target)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/stack.sh
SUBQ_SETUP_CHECK_SCRIPT="$(config_get --env SUBQ_SETUP_CHECK_SCRIPT stack.subq_setup.check_script)" || return 1
