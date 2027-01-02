#!/usr/bin/env bash
# ==============================================================================
# zen-containers.sh (30-apps)
# Contenedores de Zen derivados de .chezmoidata/webapps.json (SSoT).
# Fusión no destructiva e idempotente: agrega contenedores faltantes por etiqueta,
# nunca borra contenedores existentes del usuario ni reescribe si no hay cambios.
# ==============================================================================
set -Eeuo pipefail

_zen_containers_pack_dir() {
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

  local zen_home=""
  if [[ -n ${RF_ZEN_HOME+x} ]]; then
    zen_home="$RF_ZEN_HOME"
  else
    local xdg_zen="${XDG_CONFIG_HOME:-$target_home/.config}/zen"
    if [[ -f "$xdg_zen/profiles.ini" ]]; then
      zen_home="$xdg_zen"
    else
      local xdg_default="" d=""
      for d in "$xdg_zen"/*/; do
        [[ -d $d ]] || continue
        case "$(basename "$d")" in
          *.Default*)
            xdg_default=1
            break
            ;;
        esac
      done
      if [[ -n $xdg_default ]]; then
        zen_home="$xdg_zen"
      else
        zen_home="$target_home/.zen"
      fi
    fi
  fi

  local pack_dir="" manifest=""
  pack_dir="$(_zen_containers_pack_dir)"
  manifest="$pack_dir/.chezmoidata/webapps.json"

  local profile="" ruta=""
  if [[ -f "$zen_home/profiles.ini" ]]; then
    ruta="$(
      python3 - "$zen_home/profiles.ini" "$zen_home" << 'PYINI'
import configparser
import sys
from pathlib import Path

ini = configparser.ConfigParser()
ini.read(sys.argv[1])
zen_home = Path(sys.argv[2])


def abs_path(ruta: str, is_relative: bool) -> Path:
    p = Path(ruta)
    if not is_relative or p.is_absolute():
        return p
    return zen_home / ruta


installs = []
for seccion in ini.sections():
    if not seccion.lower().startswith("install"):
        continue
    default = ini[seccion].get("Default", "").strip()
    if not default:
        continue
    locked = ini[seccion].getint("Locked", fallback=0)
    is_relative = True
    for pseccion in ini.sections():
        if not pseccion.lower().startswith("profile"):
            continue
        if ini[pseccion].get("Path", "") == default:
            is_relative = ini[pseccion].getint("IsRelative", fallback=1) == 1
            break
    installs.append((locked, default, is_relative))

if installs:
    installs.sort(key=lambda t: t[0], reverse=True)
    existentes = [(locked, r, rel) for locked, r, rel in installs if abs_path(r, rel).exists()]
    elegidos = existentes if existentes else installs
    _, r, is_relative = elegidos[0]
    print(str(abs_path(r, is_relative)))
    raise SystemExit(0)

candidatos = []
for seccion in ini.sections():
    if not seccion.lower().startswith("profile"):
        continue
    r = ini[seccion].get("Path", "")
    if not r:
        continue
    is_relative = ini[seccion].getint("IsRelative", fallback=1) == 1
    candidatos.append((ini[seccion].getint("Default", fallback=0), r, is_relative))
candidatos.sort(key=lambda t: t[0], reverse=True)
if candidatos:
    _, r, is_relative = candidatos[0]
    print(str(abs_path(r, is_relative)))
PYINI
    )"
    if [[ -n $ruta ]]; then
      profile="$ruta"
    fi
  fi

  if [[ -z $profile ]]; then
    local d="" base=""
    for d in "$zen_home"/*/; do
      [[ -d $d ]] || continue
      base="$(basename "$d")"
      case "$base" in
        *.Default*)
          profile="${d%/}"
          break
          ;;
      esac
    done
  fi

  if [[ -z $profile ]]; then
    if [[ $mode == "sync" ]]; then
      printf '==> [zen] Sin perfil de Zen en %s; los contenedores se crearan cuando exista el perfil.\n' "$zen_home"
    fi
    return 0
  fi

  local rc=0
  python3 - "$profile/containers.json" "$manifest" "$mode" << 'PY' || rc=$?
import json
import pathlib
import sys

cpath = pathlib.Path(sys.argv[1])
raw_manifest = json.loads(pathlib.Path(sys.argv[2]).read_text(encoding="utf-8"))
webapps = raw_manifest["webapps"] if isinstance(raw_manifest, dict) else raw_manifest
mode = sys.argv[3]
want = [(w["container"], w["container_color"], w["container_icon"]) for w in webapps]

if cpath.exists():
    data = json.loads(cpath.read_text(encoding="utf-8"))
else:
    data = {"version": 4, "lastUserContextId": 0, "identities": []}

identities = data.setdefault("identities", [])
have = {i.get("publicLabel") for i in identities}
nxt = int(data.get("lastUserContextId", 0))
agregados = 0
for label, color, icon in want:
    if label in have:
        continue
    nxt += 1
    identities.append({
        "userContextId": nxt,
        "publicLabel": label,
        "icon": icon,
        "color": color,
        "accessKey": None,
    })
    agregados += 1

needs_write = (not cpath.exists()) or agregados > 0 or data.get("version") != 4

if mode == "check":
    raise SystemExit(1 if needs_write else 0)

if mode == "dry-run":
    print(f"==> [zen] [DRY-RUN] Contenedores en {cpath}: {agregados} pendientes.")
    raise SystemExit(0)

if not needs_write:
    print(f"==> [zen] Contenedores sincronizados en {cpath}: 0 nuevos, {len(identities)} en total.")
    raise SystemExit(0)

data["lastUserContextId"] = max(nxt, int(data.get("lastUserContextId", 0)))
data["version"] = 4

out = cpath.with_name("containers.json.tmp")
out.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
out.replace(cpath)
print(f"==> [zen] Contenedores sincronizados en {cpath}: {agregados} nuevos, {len(identities)} en total.")
PY
  return "$rc"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
