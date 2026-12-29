#!/usr/bin/env bash
# pacman-repo.yaml: signing keys and pacman paths for the personal pacman
# repository (ADR 0002 of omarchy-personal-repo, ADR-012 of fork-docs).
# The signing keys are fixed on purpose: the environment cannot override them.

set -Eeuo pipefail

# shellcheck disable=SC2034 # read by the modules that load the runtime
KEY_ID="$(config_get pacman_repo.signing_key.key_id)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
FINGERPRINT="$(config_get pacman_repo.signing_key.fingerprint)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
KEY_URL="$(config_get pacman_repo.signing_key.key_url)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
OLD_KEY_ID="$(config_get pacman_repo.retired_key.key_id)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
OLD_FINGERPRINT="$(config_get pacman_repo.retired_key.fingerprint)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
readonly KEY_ID FINGERPRINT KEY_URL OLD_KEY_ID OLD_FINGERPRINT
# shellcheck disable=SC2034 # read by the modules that load the runtime
VENDORED_KEY="$(config_path --env VENDORED_KEY pacman_repo.signing_key.vendored "$HAKU_ROOT")" || return 1
[[ -f $VENDORED_KEY ]] || config_fail "the vendored public key $VENDORED_KEY does not exist." || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
PACMAN_CONF="$(config_get --env PACMAN_CONF pacman_repo.pacman_conf)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
PACMAN_D="$(config_get --env PACMAN_D pacman_repo.pacman_d)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/pacman-repo.sh
PACMAN_REPO_NAME="$(config_get pacman_repo.repo_name)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/pacman-repo.sh
PACMAN_REPO_SIG_LEVEL="$(config_get pacman_repo.sig_level)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/pacman-repo.sh
PACMAN_DROPIN_FILE="$(config_get pacman_repo.dropin_file)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/pacman-repo.sh
PACMAN_DEV_FLAG_FILE="$(config_get pacman_repo.dev_flag_file)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/pacman-repo.sh
declare -ga PACMAN_REPO_SERVERS=()
config_array PACMAN_REPO_SERVERS pacman_repo.servers || return 1
# shellcheck disable=SC2034 # read by runtime/lib/pacman-hook.sh
PACMAN_HOOK_DIR="$(config_path --env PACMAN_HOOK_DIR pacman_repo.hook_dir "$USER_HOME")" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/pacman-hook.sh
PACMAN_HOOK_FILE="$(config_get pacman_repo.hook_file)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/pacman-hook.sh
PACMAN_SYNC_DB="$(config_get --env PACMAN_SYNC_DB pacman_repo.sync_db)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/pacman-hook.sh
declare -ga PACMAN_IGNORE_PKGS=()
config_array PACMAN_IGNORE_PKGS pacman_repo.ignore_pkgs || return 1
# shellcheck disable=SC2034 # read by runtime/lib/pacman-hook.sh
declare -ga PACMAN_INCLUDE_ANCHORS=()
config_array PACMAN_INCLUDE_ANCHORS pacman_repo.include_anchors || return 1
