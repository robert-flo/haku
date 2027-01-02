#!/usr/bin/env bash
# ==============================================================================
# zen-webapp-shortcuts.sh (30-apps)
# Un lanzador .desktop por webapp, derivado de .chezmoidata/webapps.json.
# Idempotente: solo escribe archivos ausentes o distintos y solo refresca la
# base de datos de escritorio cuando hubo cambios reales.
# ==============================================================================
set -Eeuo pipefail

_zen_shortcuts_pack_dir() {
  if [[ -n ${SS_PACK_DIR:-} && -d ${SS_PACK_DIR} ]]; then
    printf '%s\n' "$SS_PACK_DIR"
  else
    (cd "$(dirname "${BASH_SOURCE[0]}")/../../../dotfiles/packs/30-apps" && pwd -P)
  fi
}

ss_module_run() {
  local mode="${1:-sync}"
  local target_home="${SS_HOME:-$HOME}"
  local shell_type="${SS_SHELL_TYPE:-clavis}"

  if [[ $shell_type != "clavis" ]]; then
    if [[ $mode == "sync" ]]; then
      printf '==> [zen] Shell %s: las webapps en Zen por contenedores son solo de clavis; omitiendo.\n' "$shell_type"
    fi
    return 0
  fi

  local pack_dir="" manifest="" desktop_dir="" icon_dir=""
  pack_dir="$(_zen_shortcuts_pack_dir)"
  manifest="$pack_dir/.chezmoidata/webapps.json"
  desktop_dir="${XDG_DATA_HOME:-$target_home/.local/share}/applications"
  icon_dir="$desktop_dir/icons"

  if [[ $mode == "check" ]]; then
    local check_rc=0
    python3 - "$manifest" "$desktop_dir" << 'PY' || check_rc=$?
import json
import pathlib
import sys

raw = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
zen_bin = raw.get("zen_binary", "zen-browser")
webapps = raw["webapps"]
desktop_dir = pathlib.Path(sys.argv[2])
icon_dir = desktop_dir / "icons"

for w in webapps:
    name = w["container"]
    exec_line = '{} --new-window "ext+container:name={}&url={}"'.format(zen_bin, name, w["url"])
    entry = "\n".join([
        "[Desktop Entry]",
        "Version=1.0",
        "Type=Application",
        "Name=" + name,
        "Comment={} web en el contenedor {} (Zen)".format(w["service"], name),
        "Exec=" + exec_line,
        "Icon=" + str(icon_dir / w["icon"]),
        "Terminal=false",
        "StartupNotify=true",
        "Categories=Network;",
        "",
    ])
    target = desktop_dir / (w["id"] + ".desktop")
    if not target.is_file() or target.read_text(encoding="utf-8") != entry:
        raise SystemExit(1)
raise SystemExit(0)
PY
    return "$check_rc"
  fi

  if [[ $mode == "dry-run" ]]; then
    printf '==> [zen] [DRY-RUN] Evaluaría accesos .desktop de webapps Zen en %s.\n' "$desktop_dir"
    return 0
  fi

  mkdir -p "$desktop_dir" "$icon_dir"

  local sync_out=""
  sync_out="$(
    python3 - "$manifest" "$desktop_dir" << 'PY'
import json
import pathlib
import sys

raw = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
zen_bin = raw.get("zen_binary", "zen-browser")
webapps = raw["webapps"]
desktop_dir = pathlib.Path(sys.argv[2])
icon_dir = desktop_dir / "icons"

written = 0
for w in webapps:
    name = w["container"]
    exec_line = '{} --new-window "ext+container:name={}&url={}"'.format(zen_bin, name, w["url"])
    entry = "\n".join([
        "[Desktop Entry]",
        "Version=1.0",
        "Type=Application",
        "Name=" + name,
        "Comment={} web en el contenedor {} (Zen)".format(w["service"], name),
        "Exec=" + exec_line,
        "Icon=" + str(icon_dir / w["icon"]),
        "Terminal=false",
        "StartupNotify=true",
        "Categories=Network;",
        "",
    ])
    target = desktop_dir / (w["id"] + ".desktop")
    if target.is_file() and target.read_text(encoding="utf-8") == entry:
        continue
    tmp = target.with_name(target.name + ".tmp")
    tmp.write_text(entry, encoding="utf-8")
    tmp.replace(target)
    written += 1

print(f"WRITTEN={written}")
print(f"==> [zen] {len(webapps)} accesos .desktop verificados ({written} actualizados) en {desktop_dir}.")
PY
  )"
  printf '%s\n' "$sync_out" | grep -v '^WRITTEN=' || true

  if ! grep -Fxq 'WRITTEN=0' <<< "$sync_out"; then
    if command -v update-desktop-database > /dev/null 2>&1; then
      update-desktop-database "$desktop_dir" 2> /dev/null || true
    fi
  fi
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
