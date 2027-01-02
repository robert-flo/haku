#!/usr/bin/env bash
# ==============================================================================
# vscode-seed.sh (30-apps)
# Invoca el sembrador empaquetado de VS Code (seed-vscode-config en haku-tools)
# de forma estricta, idempotente y sin sudo para el usuario objetivo.
# ==============================================================================
set -Eeuo pipefail

_vscode_json_has_content() {
  local file="$1"
  local empty_token="$2"
  [[ -f $file ]] || return 1
  local compact=""
  compact="$(tr -d '[:space:]' < "$file")"
  [[ -n $compact && $compact != "$empty_token" ]]
}

ss_module_run() {
  local mode="${1:-sync}"
  local target_home="${SS_HOME:-$HOME}"
  local seed_bin="${VSCODE_SEED_BIN:-seed-vscode-config}"

  if ! command -v "$seed_bin" > /dev/null 2>&1; then
    return 0
  fi

  local source_dir="${VSCODE_CONFIG_SHARE_DIR:-/usr/share/vscode-config}"
  if [[ -z ${VSCODE_SEED_BIN:-} && ! -d $source_dir ]]; then
    return 0
  fi

  local vscode_dir="${VSCODE_CONFIG_USER_DIR:-${XDG_CONFIG_HOME:-$target_home/.config}/Code/User}"
  local state_dir="${VSCODE_CONFIG_STATE_DIR:-${XDG_STATE_HOME:-$target_home/.local/state}/vscode-config}"
  local marker="${VSCODE_CONFIG_MARKER:-$state_dir/seed-vscode.done}"
  local skip_ext="${SKIP_EXTENSIONS:-0}"
  if [[ ${SS_DISPOSABLE:-false} == "true" && -z ${SKIP_EXTENSIONS:-} ]]; then
    skip_ext="1"
  fi

  local already_seeded=false
  if [[ -f $marker ]]; then
    already_seeded=true
  elif _vscode_json_has_content "$vscode_dir/settings.json" "{}" &&
    _vscode_json_has_content "$vscode_dir/keybindings.json" "[]"; then
    already_seeded=true
  fi

  case "$mode" in
    check)
      [[ $already_seeded == true ]] && return 0 || return 1
      ;;
    dry-run)
      HOME="$target_home" \
        SKIP_EXTENSIONS="$skip_ext" \
        VSCODE_CONFIG_SHARE_DIR="$source_dir" \
        VSCODE_CONFIG_USER_DIR="$vscode_dir" \
        VSCODE_CONFIG_STATE_DIR="$state_dir" \
        VSCODE_CONFIG_MARKER="$marker" \
        "$seed_bin" --dry-run
      ;;
    sync)
      if [[ $already_seeded == true ]]; then
        return 0
      fi
      HOME="$target_home" \
        SKIP_EXTENSIONS="$skip_ext" \
        VSCODE_CONFIG_SHARE_DIR="$source_dir" \
        VSCODE_CONFIG_USER_DIR="$vscode_dir" \
        VSCODE_CONFIG_STATE_DIR="$state_dir" \
        VSCODE_CONFIG_MARKER="$marker" \
        "$seed_bin"
      ;;
  esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
