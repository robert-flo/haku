#!/usr/bin/env bash
# ==============================================================================
# monocode-provider.sh (20-agents)
# Fija OpenCode como proveedor por defecto de MonoCode cuando su base SQLite ya
# existe, sin versionar la base ni tocar otras preferencias.
# ==============================================================================
set -Eeuo pipefail

ss_module_run() {
  local mode="${1:-sync}"
  local target_home="${SS_HOME:-$HOME}"
  local db="${MONOCODE_DB:-$target_home/.local/share/com.monocode.desktop/monocode.db.gpui.sqlite3}"
  local shim="${MONOCODE_OPENCODE_BIN:-$target_home/.local/share/mise/shims/opencode}"

  if [[ ! -s $db ]]; then
    if [[ $mode == "sync" ]]; then
      printf '==> [session-sync] MonoCode todavía no tiene base; el proveedor queda para cuando la cree.\n'
    fi
    return 0
  fi

  if ! command -v python3 > /dev/null 2>&1; then
    printf '==> [session-sync] Error: python3 no está disponible para MonoCode.\n' >&2
    return 1
  fi

  if [[ $mode == "check" ]]; then
    local check_rc=0
    python3 - "$db" "$shim" << 'PY' || check_rc=$?
import json
import sqlite3
import sys

db, shim = sys.argv[1], sys.argv[2]
con = sqlite3.connect(db)
try:
    row = con.execute("select value from settings where key = 'workspace'").fetchone()
except sqlite3.Error:
    sys.exit(0)
if row is None:
    sys.exit(0)
data = json.loads(row[0])
prefs = data.get("preferences") or {}
paths = prefs.get("binary_paths") if isinstance(prefs.get("binary_paths"), dict) else {}
if prefs.get("default_provider") == "opencode" and paths.get("opencode") == shim:
    sys.exit(0)
sys.exit(1)
PY
    return "$check_rc"
  fi

  if [[ $mode == "dry-run" ]]; then
    printf '==> [session-sync] [DRY-RUN] Verificaría proveedor OpenCode en MonoCode (%s).\n' "$db"
    return 0
  fi

  local status=0
  python3 - "$db" "$shim" << 'PY' || status=$?
import json
import sqlite3
import sys

db, shim = sys.argv[1], sys.argv[2]
con = sqlite3.connect(db)
try:
    row = con.execute("select value from settings where key = 'workspace'").fetchone()
except sqlite3.Error as exc:
    print(f"==> [session-sync] MonoCode: no se pudo leer settings ({exc})", file=sys.stderr)
    sys.exit(2)
if row is None:
    print("==> [session-sync] MonoCode: la base no tiene settings.workspace; no se toca.")
    sys.exit(0)
data = json.loads(row[0])
prefs = data.setdefault("preferences", {})
paths = prefs.get("binary_paths")
if not isinstance(paths, dict):
    paths = {}
changed = False
if prefs.get("default_provider") != "opencode":
    prefs["default_provider"] = "opencode"
    changed = True
if paths.get("opencode") != shim:
    paths["opencode"] = shim
    prefs["binary_paths"] = paths
    changed = True
if not changed:
    print("==> [session-sync] MonoCode ya usa opencode.")
    sys.exit(0)
con.execute(
    "update settings set value = ? where key = 'workspace'",
    (json.dumps(data, separators=(",", ":")),),
)
con.commit()
print("==> [session-sync] MonoCode: proveedor por defecto opencode.")
PY

  if ((status != 0)); then
    if [[ ${RF_APPLY_FULL:-0} == "1" ]]; then
      printf '==> [session-sync] ERROR: apply completo (make apply*): no se pudo fijar el proveedor de MonoCode (código %d).\n' "$status" >&2
      return "$status"
    fi
    printf '==> [session-sync] Aviso: no se pudo fijar el proveedor de MonoCode (código %d).\n' "$status"
    return 0
  fi

  if pgrep -x monocode-gpui > /dev/null 2>&1; then
    printf '==> [session-sync] MonoCode está abierto: hay que cerrarlo y abrirlo para que tome el proveedor.\n'
  fi
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
