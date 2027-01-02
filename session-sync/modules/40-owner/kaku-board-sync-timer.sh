#!/usr/bin/env bash
# ==============================================================================
# kaku-board-sync-timer.sh (40-owner)
# Instala y reconcilia de forma 100% idempotente el servicio y timer systemd de
# usuario `rf-kaku-board-sync` para respaldar el tablero cada hora (exclusivo
# para el usuario dueño) y asegura linger cuando está disponible.
# ==============================================================================
set -Eeuo pipefail

ss_module_run() {
  local mode="${1:-sync}"
  local is_disposable="${SS_DISPOSABLE:-false}"

  if [[ $is_disposable == "true" ]]; then
    return 0
  fi

  local TARGET_HOME="${RF_KAKU_BOARD_SYNC_HOME:-${SS_HOME:-$HOME}}"
  local OWNER_USER="${RF_KAKU_BOARD_SYNC_OWNER:-niri}"
  local CURRENT_USER="${RF_KAKU_BOARD_SYNC_USER:-${SS_USER:-${USER:-$(id -un)}}}"
  local SCRIPT_PATH="${RF_KAKU_BOARD_SYNC_BIN:-$TARGET_HOME/.local/bin/rf-kaku-board-sync}"
  local UNIT_DIR="${RF_KAKU_BOARD_SYNC_UNIT_DIR:-$TARGET_HOME/.config/systemd/user}"
  local SYSTEMCTL_BIN="${RF_KAKU_BOARD_SYNC_SYSTEMCTL:-systemctl}"
  local LOGINCTL_BIN="${RF_KAKU_BOARD_SYNC_LOGINCTL:-loginctl}"
  local STORE="${RF_KAKU_BOARD_STORE:-${OPENBOARD_STORE:-/z/kaku-board/OpenBoard.sqlite}}"
  local SQLITE_BIN="${RF_KAKU_BOARD_SQLITE:-sqlite3}"
  local STATS_BIN="${RF_KAKU_BOARD_STATS:-$TARGET_HOME/.local/bin/rf-kaku-board-stats}"
  local pack_stats="${SS_PACK_DIR:-}/dot_local/bin/executable_rf-kaku-board-stats"

  if [[ $CURRENT_USER != "$OWNER_USER" ]]; then
    if [[ $mode == "sync" ]]; then
      printf '==> [session-sync] El timer rf-kaku-board-sync está reservado para el usuario dueño (%s); omitido para %s.\n' \
        "$OWNER_USER" "$CURRENT_USER"
    fi
    return 0
  fi

  store_has_data() {
    local store="$1" helper="$STATS_BIN" line="" projects=0 tasks=0
    [[ -f $store ]] || return 1
    if [[ ! -x $helper && -x $pack_stats ]]; then
      helper="$pack_stats"
    fi
    if [[ ! -x $helper ]]; then
      helper="$(command -v rf-kaku-board-stats 2> /dev/null || true)"
    fi
    [[ -n $helper && -x $helper ]] || return 1
    line="$(SQLITE3="$SQLITE_BIN" "$helper" --store "$store" 2> /dev/null)" || return 1
    projects="$(printf '%s\n' "$line" | sed -n 's/.*projects=\([^ ]*\).*/\1/p')"
    tasks="$(printf '%s\n' "$line" | sed -n 's/.*tasks=\([^ ]*\).*/\1/p')"
    [[ $projects =~ ^[0-9]+$ ]] || projects=0
    [[ $tasks =~ ^[0-9]+$ ]] || tasks=0
    ((projects > 0 || tasks > 0))
  }

  local service_content="" timer_content=""
  service_content="$(
    cat << EOF
[Unit]
Description=Respaldo horario del tablero de kaku-board en kaku-board-data
After=network-online.target
Wants=network-online.target
ConditionPathExists=$SCRIPT_PATH

[Service]
Type=oneshot
Nice=15
IOSchedulingClass=idle
TimeoutStartSec=5min
Environment=PATH=$TARGET_HOME/.local/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=$SCRIPT_PATH
EOF
  )"

  timer_content="$(
    cat << 'EOF'
[Unit]
Description=Respaldar el tablero de kaku-board cada hora

[Timer]
OnCalendar=hourly
RandomizedDelaySec=5min
Persistent=true
Unit=rf-kaku-board-sync.service

[Install]
WantedBy=timers.target
EOF
  )"

  local svc_file="$UNIT_DIR/rf-kaku-board-sync.service"
  local tmr_file="$UNIT_DIR/rf-kaku-board-sync.timer"
  local timer_link="$UNIT_DIR/timers.target.wants/rf-kaku-board-sync.timer"
  local want_enabled=false
  if store_has_data "$STORE"; then
    want_enabled=true
  fi

  local svc_ok=false tmr_ok=false link_ok=false
  [[ -f $svc_file && $(< "$svc_file") == "$service_content" ]] && svc_ok=true
  [[ -f $tmr_file && $(< "$tmr_file") == "$timer_content" ]] && tmr_ok=true

  if [[ $want_enabled == true ]]; then
    [[ -L $timer_link && $(readlink "$timer_link") == "../rf-kaku-board-sync.timer" ]] && link_ok=true
  else
    [[ ! -e $timer_link && ! -L $timer_link ]] && link_ok=true
  fi

  if [[ $mode == "check" ]]; then
    if [[ $svc_ok == true && $tmr_ok == true && $link_ok == true ]]; then
      return 0
    fi
    return 1
  fi

  if [[ $mode == "dry-run" ]]; then
    if [[ $svc_ok != true || $tmr_ok != true || $link_ok != true ]]; then
      printf '==> [session-sync] [DRY-RUN] Actualizaría rf-kaku-board-sync.timer para %s (enabled=%s).\n' \
        "$CURRENT_USER" "$want_enabled"
    fi
    return 0
  fi

  printf '==> [session-sync] Configurando respaldo horario de kaku-board (rf-kaku-board-sync.timer) para %s...\n' "$CURRENT_USER"

  mkdir -p "$UNIT_DIR" "$UNIT_DIR/timers.target.wants"
  local units_changed=false
  if [[ $svc_ok != true ]]; then
    printf '%s\n' "$service_content" > "$svc_file"
    units_changed=true
  fi
  if [[ $tmr_ok != true ]]; then
    printf '%s\n' "$timer_content" > "$tmr_file"
    units_changed=true
  fi

  local has_bus=0
  if command -v "$SYSTEMCTL_BIN" > /dev/null 2>&1 && "$SYSTEMCTL_BIN" --user daemon-reload > /dev/null 2>&1; then
    has_bus=1
  fi

  if [[ $want_enabled == true ]]; then
    if [[ $link_ok != true ]]; then
      ln -sfn "../rf-kaku-board-sync.timer" "$timer_link"
      units_changed=true
    fi
    if ((has_bus == 1)); then
      if [[ $units_changed == true ]] || ! "$SYSTEMCTL_BIN" --user is-active --quiet rf-kaku-board-sync.timer > /dev/null 2>&1; then
        "$SYSTEMCTL_BIN" --user enable --now rf-kaku-board-sync.timer > /dev/null 2>&1 || true
      fi
      printf '==> [session-sync] rf-kaku-board-sync.timer activo.\n'
    else
      printf '==> [session-sync] Sin bus systemd --user; rf-kaku-board-sync.timer queda habilitado en disco para el próximo login.\n'
    fi
  else
    rm -f "$timer_link"
    if ((has_bus == 1)) && [[ $units_changed == true || $link_ok != true ]]; then
      "$SYSTEMCTL_BIN" --user disable --now rf-kaku-board-sync.timer > /dev/null 2>&1 || true
    fi
    printf '==> [session-sync] Aviso: %s no tiene proyectos ni tareas; rf-kaku-board-sync.timer queda instalado pero desactivado.\n' "$STORE"
  fi

  if ! command -v "$LOGINCTL_BIN" > /dev/null 2>&1; then
    printf '==> [session-sync] Aviso: %s no disponible; no se pudo verificar linger para %s.\n' "$LOGINCTL_BIN" "$OWNER_USER"
    return 0
  fi

  local linger_state=""
  linger_state="$("$LOGINCTL_BIN" show-user "$OWNER_USER" -p Linger --value 2> /dev/null || true)"
  if [[ $linger_state == "yes" ]]; then
    return 0
  fi

  if "$LOGINCTL_BIN" enable-linger "$OWNER_USER" > /dev/null 2>&1; then
    printf '==> [session-sync] Linger habilitado para %s.\n' "$OWNER_USER"
    return 0
  fi

  printf '==> [session-sync] Aviso: linger no está activo para %s; omitido en sesión de usuario.\n' "$OWNER_USER"
  return 0
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
