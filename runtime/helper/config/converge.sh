#!/usr/bin/env bash
# converge.yaml: opt-in layer flags and parameters for workstation-converge
# layers 02-07 (blocks C7-C12).

set -Eeuo pipefail

# shellcheck disable=SC2034 # read by runtime/lib/converge-layers.sh
CONVERGE_LAYER_02="$(config_get converge.layer_02)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/converge-layers.sh
CONVERGE_LAYER_03="$(config_get converge.layer_03)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/converge-layers.sh
CONVERGE_LAYER_04="$(config_get converge.layer_04)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/converge-layers.sh
CONVERGE_LAYER_05="$(config_get converge.layer_05)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/converge-layers.sh
CONVERGE_LAYER_07="$(config_get converge.layer_07)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/converge-layers.sh
CONVERGE_WALLPAPERS_DIR="$(config_get converge.wallpapers_dir)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/converge-layers.sh
CONVERGE_WALLPAPERS_REPO="$(config_get converge.wallpapers_repo)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/converge-layers.sh
CONVERGE_NVIMS_DIR="$(config_get converge.nvims_dir)" || return 1
# shellcheck disable=SC2034 # read by runtime/lib/converge-layers.sh
declare -ga CONVERGE_NVIMS_REPOS=()
config_array CONVERGE_NVIMS_REPOS converge.nvims_repos || return 1
# shellcheck disable=SC2034 # read by runtime/lib/converge-layers.sh
declare -ga CONVERGE_TIMERS=()
config_array CONVERGE_TIMERS converge.timers || return 1
# shellcheck disable=SC2034 # read by runtime/lib/converge-layers.sh
declare -ga CONVERGE_OBSOLETE_FORKHUB_CONFS=()
config_array CONVERGE_OBSOLETE_FORKHUB_CONFS converge.obsolete_forkhub_confs || return 1
