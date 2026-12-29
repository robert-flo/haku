#!/usr/bin/env bash
# bootstrap.yaml: stage 0.2a, bootstrap tools and GitHub CLI auth.

set -Eeuo pipefail

# shellcheck disable=SC2034 # read by runtime/lib/bootstrap.sh
declare -ga BOOTSTRAP_PREREQ_PACKAGES=() BOOTSTRAP_TOOLS=()
config_array BOOTSTRAP_PREREQ_PACKAGES bootstrap.prereq_packages || return 1
config_array BOOTSTRAP_TOOLS bootstrap.tools package repo binary ref || return 1
# shellcheck disable=SC2034 # read by runtime/lib/bootstrap.sh
BOOTSTRAP_GH_BIN="$(config_get --env BOOTSTRAP_GH_BIN bootstrap.gh_bin)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/bootstrap.sh
BOOTSTRAP_GIT_SETUP_BIN="$(config_get --env BOOTSTRAP_GIT_SETUP_BIN bootstrap.git_setup_bin)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/bootstrap.sh
BOOTSTRAP_GIT_SETUP_SUBCOMMAND="$(config_get bootstrap.git_setup_subcommand)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/bootstrap.sh
BOOTSTRAP_TTY="$(config_get --env BOOTSTRAP_TTY bootstrap.tty_device)" || return 1
