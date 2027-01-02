#!/usr/bin/env bash
# ==============================================================================
# kaku-board-database.sh (40-owner)
# Garantiza de forma idempotente y no destructiva que la base compartida de
# KakuBoard (/z/kaku-board/OpenBoard.sqlite) tenga datos (proyectos o tareas),
# no solo bytes de esquema.
# ==============================================================================
set -Eeuo pipefail

ss_module_run() {
  local mode="${1:-sync}"
  local is_disposable="${SS_DISPOSABLE:-false}"

  if [[ $is_disposable == "true" ]]; then
    return 0
  fi

  local target_home="${SS_HOME:-$HOME}"
  local STORE="${KAKU_BOARD_STORE:-/z/kaku-board/OpenBoard.sqlite}"
  local REPO_SLUG="${KAKU_BOARD_DATA_REPO:-rf-2027/kaku-board-data}"
  local WORKTREES_HOME="${KAKU_BOARD_WORKTREES_HOME:-/z-home-repos/repos}"
  local BARE_HOME_OVERRIDE="${KAKU_BOARD_BARE_HOME:-}"
  local REPO_DIR="${KAKU_BOARD_DATA_DIR:-$WORKTREES_HOME/kaku-board-data/main}"
  local FALLBACK_DIR="${KAKU_BOARD_DATA_FALLBACK_DIR:-/z/kaku-board-sync}"
  local WT_BIN="${KAKU_BOARD_WT_BIN:-ravn-wt}"
  local MAKE_BIN="${KAKU_BOARD_MAKE_BIN:-make}"
  local KAKU_BIN="${KAKU_BOARD_BIN:-kaku-board}"
  local OPENBOARD_BIN="${KAKU_BOARD_OPENBOARD_BIN:-openboard}"
  local SQLITE_BIN="${KAKU_BOARD_SQLITE_BIN:-sqlite3}"
  local NOTIFY_BIN="${KAKU_BOARD_NOTIFY:-${RF_KAKU_BOARD_NOTIFY:-notify-send}}"
  local SNAPSHOT_DIR="${KAKU_BOARD_SNAPSHOT_DIR:-$(dirname "$STORE")/.snapshots}"
  local SNAPSHOT_KEEP="${KAKU_BOARD_SNAPSHOT_KEEP:-30}"
  local pack_stats="${SS_PACK_DIR:-}/dot_local/bin/executable_rf-kaku-board-stats"
  local target_repo_dir=""

  XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
  export XDG_RUNTIME_DIR
  if [[ -z ${DBUS_SESSION_BUS_ADDRESS:-} && -S "$XDG_RUNTIME_DIR/bus" ]]; then
    export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
  fi

  fail_or_warn() {
    local msg="$1"
    if [[ ${RF_APPLY_FULL:-0} == "1" ]]; then
      printf '==> [session-sync] ERROR: %s\n' "$msg" >&2
      return 1
    fi
    printf '==> [session-sync] Aviso: %s\n' "$msg" >&2
    return 0
  }

  notify_crit() {
    local title="$1" body="$2"
    if command -v "$NOTIFY_BIN" > /dev/null 2>&1; then
      "$NOTIFY_BIN" -a rf-kaku-board-data -u critical "$title" "$body" > /dev/null 2>&1 || true
    fi
  }

  resolve_board_stats() {
    local cand=""
    for cand in \
      "${KAKU_BOARD_STATS:-}" \
      "${RF_KAKU_BOARD_STATS:-}" \
      "${target_repo_dir:-}/scripts/board-stats.sh" \
      "$REPO_DIR/scripts/board-stats.sh" \
      "$FALLBACK_DIR/scripts/board-stats.sh" \
      "${target_home}/.local/bin/rf-kaku-board-stats" \
      "$pack_stats" \
      "$(command -v rf-kaku-board-stats 2> /dev/null || true)"; do
      if [[ -n $cand && -x $cand ]]; then
        printf '%s' "$cand"
        return 0
      fi
    done
    return 1
  }

  run_board_stats() {
    local helper=""
    if helper="$(resolve_board_stats)"; then
      SQLITE3="$SQLITE_BIN" "$helper" "$@"
    else
      printf 'projects=0 tasks=0 lanes=0 labels=0 user_version=0 integrity=error\n'
      return 2
    fi
  }

  parse_stat() {
    local line="$1" key="$2" val=""
    val="$(printf '%s\n' "$line" | sed -n "s/.*${key}=\\([^ ]*\\).*/\\1/p")"
    printf '%s\n' "${val:-0}"
  }

  stats_has_data() {
    local line="$1" projects="" tasks=""
    projects="$(parse_stat "$line" projects)"
    tasks="$(parse_stat "$line" tasks)"
    [[ $projects =~ ^[0-9]+$ ]] || projects=0
    [[ $tasks =~ ^[0-9]+$ ]] || tasks=0
    ((projects > 0 || tasks > 0))
  }

  rotate_snapshots() {
    local dir="$1" keep="$2" i=0
    local -a snaps=()
    [[ -d $dir ]] || return 0
    mapfile -t snaps < <(find "$dir" -maxdepth 1 -type f -name 'OpenBoard-*.sqlite' -printf '%T@ %p\n' 2> /dev/null | sort -nr | awk '{ $1=""; sub(/^ /,""); print }')
    if ((${#snaps[@]} > keep)); then
      for ((i = keep; i < ${#snaps[@]}; i++)); do
        rm -f "${snaps[i]}"
      done
    fi
  }

  snapshot_store() {
    local store="$1" line="${2:-}" p=0 t=0 ts="" dest=""
    mkdir -p "$SNAPSHOT_DIR"
    if [[ -n $line ]]; then
      p="$(parse_stat "$line" projects)"
      t="$(parse_stat "$line" tasks)"
    fi
    ts="$(date +%Y%m%d-%H%M%S)"
    dest="$SNAPSHOT_DIR/OpenBoard-${ts}-p${p}-t${t}.sqlite"
    if ! "$SQLITE_BIN" "$store" ".backup '$dest'" > /dev/null 2>&1; then
      cp -a "$store" "$dest" 2> /dev/null || true
    fi
    rotate_snapshots "$SNAPSHOT_DIR" "$SNAPSHOT_KEEP"
    printf '%s\n' "$dest"
  }

  store_is_open() {
    local store="$1" self=$$ inode="" fd="" pid=""
    if command -v lsof > /dev/null 2>&1; then
      if lsof -t -- "$store" "$store-wal" "$store-shm" > /dev/null 2>&1; then
        return 0
      fi
    fi
    if command -v fuser > /dev/null 2>&1; then
      if fuser "$store" "$store-wal" "$store-shm" > /dev/null 2>&1; then
        return 0
      fi
    fi
    inode="$(stat -c '%i' "$store" 2> /dev/null || true)"
    [[ -n $inode ]] || return 1
    for fd in /proc/[0-9]*/fd/*; do
      pid="${fd#/proc/}"
      pid="${pid%%/*}"
      [[ $pid == "$self" ]] && continue
      if [[ "$(stat -L -c '%i' "$fd" 2> /dev/null || true)" == "$inode" ]]; then
        return 0
      fi
    done
    return 1
  }

  dump_has_data() {
    local dump="$1" line="" rc=0
    [[ -f $dump ]] || return 1
    line="$(run_board_stats --dump "$dump")" || rc=$?
    ((rc == 0)) || return 1
    stats_has_data "$line"
  }

  resolve_repo_dir() {
    if [[ -f "$REPO_DIR/Makefile" ]] && dump_has_data "$REPO_DIR/board.sql"; then
      printf '%s\n' "$REPO_DIR"
      return 0
    fi
    if [[ -n $FALLBACK_DIR && -f "$FALLBACK_DIR/Makefile" ]] && dump_has_data "$FALLBACK_DIR/board.sql"; then
      printf '%s\n' "$FALLBACK_DIR"
      return 0
    fi
    return 1
  }

  # 1. Inspect existing store by rows and SQLite integrity (never by file size).
  if [[ -e $STORE ]]; then
    if ! command -v "$SQLITE_BIN" > /dev/null 2>&1; then
      [[ $mode == "check" ]] && return 1
      fail_or_warn "faltan herramientas para kaku-board-data ($SQLITE_BIN). Instala primero sqlite."
      return $?
    fi
    local store_line="" store_rc=0
    store_line="$(run_board_stats --store "$STORE")" || store_rc=$?
    if ((store_rc == 2)) || [[ $(parse_stat "$store_line" integrity) != "ok" ]]; then
      if [[ $mode == "check" ]]; then
        return 1
      fi
      if [[ $mode == "dry-run" ]]; then
        printf '==> [session-sync] [DRY-RUN] Detectada base corrupta en %s.\n' "$STORE" >&2
        return 1
      fi
      snapshot_store "$STORE" "$store_line" > /dev/null || true
      notify_crit "kaku-board: base dañada" \
        "La base $STORE está corrupta. No se reemplaza sola; restaurá desde un snapshot o del historial."
      printf '==> [session-sync] ERROR: %s está corrupta (integrity=%s); no se reemplaza.\n' \
        "$STORE" "$(parse_stat "$store_line" integrity)" >&2
      return 1
    fi
    if stats_has_data "$store_line"; then
      if [[ $mode == "sync" ]]; then
        printf '==> [session-sync] Base de datos kaku-board ya instalada (%s proyectos, %s tareas).\n' \
          "$(parse_stat "$store_line" projects)" "$(parse_stat "$store_line" tasks)"
      fi
      return 0
    fi

    # Schema-only store: needs replacement.
    if [[ $mode == "check" ]]; then
      return 1
    fi
    if [[ $mode == "dry-run" ]]; then
      printf '==> [session-sync] [DRY-RUN] Reemplazaría base solo-esquema en %s con volcado con datos.\n' "$STORE"
      return 0
    fi

    printf '==> [session-sync] %s tiene solo esquema (0 proyectos, 0 tareas); se reemplaza con el volcado con datos.\n' "$STORE"
    if store_is_open "$STORE"; then
      snapshot_store "$STORE" "$store_line" > /dev/null || true
      notify_crit "kaku-board: base abierta" \
        "La base solo tiene esquema y está abierta. Cerrá OpenBoard/KakuBoard y los agentes y corré haku session-sync de nuevo."
      fail_or_warn "cerrá OpenBoard/KakuBoard y los agentes y corré haku session-sync de nuevo (la base $STORE está abierta y solo tiene esquema)."
      return $?
    fi
    snapshot_store "$STORE" "$store_line" > /dev/null || true
  else
    if [[ $mode == "check" ]]; then
      return 1
    fi
    if [[ $mode == "dry-run" ]]; then
      printf '==> [session-sync] [DRY-RUN] Inicializaría base de datos kaku-board en %s.\n' "$STORE"
      return 0
    fi
  fi

  # 2. Verify required binaries exist.
  local -a missing_tools=()
  local tool=""
  for tool in "$KAKU_BIN" "$OPENBOARD_BIN" "$SQLITE_BIN" "$MAKE_BIN"; do
    if ! command -v "$tool" > /dev/null 2>&1; then
      missing_tools+=("$tool")
    fi
  done
  if ((${#missing_tools[@]} > 0)); then
    fail_or_warn "faltan herramientas para kaku-board-data (${missing_tools[*]}). Instala primero los paquetes openboard, kaku-board, sqlite y make."
    return $?
  fi

  # 3. Verify write permissions on store parent directory.
  local store_dir="" check_dir=""
  store_dir="$(dirname "$STORE")"
  check_dir="$store_dir"
  while [[ ! -e $check_dir && $check_dir != "/" ]]; do
    check_dir="$(dirname "$check_dir")"
  done
  if [[ ! -w $check_dir ]]; then
    fail_or_warn "sin permisos de escritura en $check_dir para crear $STORE."
    return $?
  fi

  # 4. Locate or clone kaku-board-data worktree with non-empty board.sql.
  if ! target_repo_dir="$(resolve_repo_dir)"; then
    if ! command -v "$WT_BIN" > /dev/null 2>&1; then
      fail_or_warn "no existe un checkout de $REPO_SLUG con board.sql con tareas y '$WT_BIN' no está en PATH para clonar."
      return $?
    fi

    printf '==> [session-sync] Repositorio kaku-board-data no encontrado; clonando %s con %s...\n' "$REPO_SLUG" "$WT_BIN"
    local -a clone_cmd=("$WT_BIN" clone)
    if [[ -n $BARE_HOME_OVERRIDE ]]; then
      clone_cmd+=(-b "$BARE_HOME_OVERRIDE")
    fi
    if [[ -n ${KAKU_BOARD_WORKTREES_HOME:-} ]]; then
      clone_cmd+=(-w "$WORKTREES_HOME")
    fi
    clone_cmd+=("$REPO_SLUG")

    if ! "${clone_cmd[@]}"; then
      fail_or_warn "falló '$WT_BIN clone $REPO_SLUG' (verifica red/SSH o clona manualmente)."
      return $?
    fi

    if ! target_repo_dir="$(resolve_repo_dir)"; then
      fail_or_warn "tras clonar $REPO_SLUG no se encontró Makefile y board.sql con tareas en $REPO_DIR."
      return $?
    fi
  fi

  # 5. Install database from dump.
  printf '==> [session-sync] Instalando base de datos kaku-board desde %s -> %s...\n' "$target_repo_dir" "$STORE"
  local -a make_args=(
    -C "$target_repo_dir"
    instalar
    "STORE=$STORE"
    "SQLITE3=$SQLITE_BIN"
  )
  if [[ -n ${KAKU_BOARD_SKIP_PERMS:-} ]]; then
    make_args+=("SKIP_PERMS=$KAKU_BOARD_SKIP_PERMS")
  fi

  if ! "$MAKE_BIN" "${make_args[@]}"; then
    fail_or_warn "falló 'make -C $target_repo_dir instalar STORE=$STORE'."
    return $?
  fi
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
