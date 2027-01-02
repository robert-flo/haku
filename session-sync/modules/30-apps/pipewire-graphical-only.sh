#!/usr/bin/env bash
# ==============================================================================
# pipewire-graphical-only.sh (30-apps)
# Retira pipewire.service, pipewire-pulse.service y filter-chain.service de
# default.target.wants para evitar que usuarios con linger=true arranquen
# PipeWire antes del login gráfico en seat0 (se usa socket activation).
# ==============================================================================
set -Eeuo pipefail

ss_module_run() {
  local mode="${1:-sync}"
  local target_home="${SS_HOME:-$HOME}"
  local target_user="${SS_USER:-${USER:-$(id -un)}}"
  local shell_type="${SS_SHELL_TYPE:-clavis}"

  if [[ $shell_type != "clavis" ]]; then
    return 0
  fi

  local wants_dir="${XDG_CONFIG_HOME:-$target_home/.config}/systemd/user/default.target.wants"
  [[ -d $wants_dir ]] || return 0

  local -a units=(pipewire.service pipewire-pulse.service filter-chain.service)
  local unit="" pending=0

  for unit in "${units[@]}"; do
    if [[ -L "$wants_dir/$unit" || -e "$wants_dir/$unit" ]]; then
      pending=$((pending + 1))
    fi
  done

  if ((pending == 0)); then
    return 0
  fi

  case "$mode" in
    check)
      return 1
      ;;
    dry-run)
      printf '==> [session-sync] [DRY-RUN] Retiraría %d enlace(s) PipeWire de %s.\n' "$pending" "$wants_dir"
      return 0
      ;;
    sync)
      local removed=0
      for unit in "${units[@]}"; do
        if [[ -L "$wants_dir/$unit" || -e "$wants_dir/$unit" ]]; then
          rm -f "$wants_dir/$unit"
          removed=$((removed + 1))
        fi
      done
      if ((removed > 0)); then
        printf '==> [session-sync] Retirados %d enlaces PipeWire de default.target.wants para %s (se usa socket activation).\n' "$removed" "$target_user"
      fi
      ;;
  esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
