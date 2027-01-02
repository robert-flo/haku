#!/usr/bin/env bash
# Runs niri-dotfiles-postinstall for Clavis desktop profiles when the managed
# Niri/Clavis configuration inputs change.

set -Eeuo pipefail

_clavis_postinstall_stamp() {
  local postinstall_bin="$1"
  local target_home="$2"
  local graphical="$3"
  local path=""
  local -a payload=("graphical=${graphical}")

  for path in \
    "$postinstall_bin" \
    "$target_home/.config/niri/config.kdl" \
    "$target_home/.config/niri/clavis/cursor.kdl" \
    "$target_home/.config/clavis/config.json"; do
    if [[ -f $path ]]; then
      payload+=("${path}:$(sha256sum "$path" | awk '{print $1}')")
    else
      payload+=("${path}:absent")
    fi
  done

  printf '%s\n' "${payload[@]}" | sha256sum | awk '{print $1}'
}

ss_module_run() {
  local mode="${1:-sync}"
  local shell_id="${SS_SHELL_ID:-}"
  local target_home="${SS_HOME:-$HOME}"
  local target_user="${SS_USER:-${USER:-$(id -un)}}"
  local graphical="${SS_HAS_GRAPHICAL_SESSION:-false}"
  local postinstall_bin="${CLAVIS_POSTINSTALL_BIN:-$target_home/.local/bin/niri-dotfiles-postinstall}"
  local stamp=""

  if [[ $shell_id != "clavis-personal" && $shell_id != "clavis-classic" ]]; then
    return 0
  fi

  if [[ ! -x $postinstall_bin ]]; then
    return 0
  fi

  stamp="$(_clavis_postinstall_stamp "$postinstall_bin" "$target_home" "$graphical")"

  if ss_stamp_matches "wm-niri-personal" "clavis-postinstall" "$stamp"; then
    return 0
  fi

  case "$mode" in
    check)
      return 1
      ;;
    dry-run)
      printf '==> [session-sync] [DRY-RUN] Ejecutaría niri-dotfiles-postinstall para %s.\n' "$target_user"
      return 0
      ;;
    sync)
      printf '==> [session-sync] Ejecutando niri-dotfiles-postinstall para %s...\n' "$target_user"
      HOME="$target_home" "$postinstall_bin" || true
      ss_stamp_write "wm-niri-personal" "clavis-postinstall" "$stamp"
      ;;
  esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
