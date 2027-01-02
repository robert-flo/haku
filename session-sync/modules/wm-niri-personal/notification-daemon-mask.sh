#!/usr/bin/env bash
# Reloads user systemd masks for conflicting notification daemons (mako, swaync,
# dunst) and stops any active instance under Clavis sessions.

set -Eeuo pipefail

_notification_mask_stamp() {
  local unit_dir="$1"
  local unit="" link=""
  local -a payload=()

  for unit in mako.service swaync.service dunst.service; do
    link="$unit_dir/$unit"
    if [[ -L $link ]]; then
      payload+=("${unit}:$(readlink "$link")")
    elif [[ -e $link ]]; then
      payload+=("${unit}:file")
    else
      payload+=("${unit}:absent")
    fi
  done

  printf '%s\n' "${payload[@]}" | sha256sum | awk '{print $1}'
}

_notification_conflict_running() {
  local systemctl_bin="$1"
  local pgrep_bin="$2"
  local has_bus="$3"
  local daemon="" uid=""

  uid="$(id -u)"

  if ((has_bus == 1)); then
    for daemon in mako swaync dunst; do
      if "$systemctl_bin" --user is-active --quiet "${daemon}.service" 2> /dev/null; then
        return 0
      fi
    done
  fi

  if command -v "$pgrep_bin" > /dev/null 2>&1; then
    for daemon in mako swaync dunst; do
      if "$pgrep_bin" -u "$uid" -x "$daemon" > /dev/null 2>&1; then
        return 0
      fi
    done
  fi

  return 1
}

ss_module_run() {
  local mode="${1:-sync}"
  local shell_type="${SS_SHELL_TYPE:-clavis}"
  local target_home="${SS_HOME:-$HOME}"
  local unit_dir="${XDG_CONFIG_HOME:-$target_home/.config}/systemd/user"
  local systemctl_bin="${NOTIFICATION_MASK_SYSTEMCTL:-systemctl}"
  local pgrep_bin="${NOTIFICATION_MASK_PGREP:-pgrep}"
  local pkill_bin="${NOTIFICATION_MASK_PKILL:-pkill}"
  local has_bus=0
  local stamp=""

  if [[ $shell_type != "clavis" ]]; then
    return 0
  fi

  if command -v "$systemctl_bin" > /dev/null 2>&1 &&
    "$systemctl_bin" --user show-environment > /dev/null 2>&1; then
    has_bus=1
  fi

  stamp="$(_notification_mask_stamp "$unit_dir")"

  local conflict_active=false
  if _notification_conflict_running "$systemctl_bin" "$pgrep_bin" "$has_bus"; then
    conflict_active=true
  fi

  if [[ $conflict_active == false ]]; then
    if ((has_bus == 0)); then
      if [[ $mode == "sync" ]]; then
        printf 'notificaciones: sin systemd --user; las máscaras quedan en disco\n'
      fi
      return 0
    fi
    if declare -F ss_stamp_matches > /dev/null 2>&1 &&
      ss_stamp_matches "wm-niri-personal" "notification-daemon-mask" "$stamp"; then
      return 0
    fi
  fi

  case "$mode" in
    check)
      return 1
      ;;
    dry-run)
      printf '==> [session-sync] [DRY-RUN] Recargaría máscaras y detendría mako/swaync/dunst.\n'
      return 0
      ;;
    sync)
      if ! command -v "$systemctl_bin" > /dev/null 2>&1 ||
        ! "$systemctl_bin" --user daemon-reload > /dev/null 2>&1; then
        printf 'notificaciones: sin systemd --user; las máscaras quedan en disco\n'
        return 0
      fi

      "$systemctl_bin" --user stop mako.service swaync.service dunst.service 2> /dev/null || true
      if command -v "$pkill_bin" > /dev/null 2>&1; then
        local uid=""
        uid="$(id -u)"
        "$pkill_bin" -u "$uid" -x mako 2> /dev/null || true
        "$pkill_bin" -u "$uid" -x swaync 2> /dev/null || true
        "$pkill_bin" -u "$uid" -x dunst 2> /dev/null || true
      fi

      if declare -F ss_stamp_write > /dev/null 2>&1; then
        ss_stamp_write "wm-niri-personal" "notification-daemon-mask" "$stamp"
      fi
      ;;
  esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
