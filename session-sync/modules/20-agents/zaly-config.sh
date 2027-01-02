#!/usr/bin/env bash
# ==============================================================================
# zaly-config.sh (20-agents)
# Mezcla el fragmento canónico scripts/zaly-settings.json en
# ~/.config/zaly/config.json sin pisar "resources" (aprobaciones locales de zaly)
# ni "mcp" (gestionado por agent-mcps.sh). Idempotente (mismo inode).
# ==============================================================================
set -Eeuo pipefail

_zaly_resolve_pack_dir() {
  if [[ -n ${SS_PACK_DIR:-} && -d ${SS_PACK_DIR} ]]; then
    printf '%s\n' "$SS_PACK_DIR"
  else
    (cd "$(dirname "${BASH_SOURCE[0]}")/../../../dotfiles/packs/20-agents" && pwd -P)
  fi
}

ss_module_run() {
  local mode="${1:-sync}"
  local target_home="${SS_HOME:-$HOME}"
  local profile_user="${SS_USER:-${USER:-$(id -un)}}"
  local is_disposable="${SS_DISPOSABLE:-false}"

  if [[ $profile_user == "guest" || $profile_user == "sandbox" || $is_disposable == "true" ]]; then
    if [[ $mode == "sync" ]]; then
      printf '==> [session-sync] Perfil invitado/sandbox: se omite la configuración de zaly.\n'
    fi
    return 0
  fi

  if ! command -v python3 > /dev/null 2>&1; then
    printf '==> [session-sync] Error: python3 no está disponible para configurar zaly.\n' >&2
    return 1
  fi

  local pack_dir="" config_dir="" config_file="" fragment=""
  pack_dir="$(_zaly_resolve_pack_dir)"
  config_dir="$target_home/.config/zaly"
  config_file="$config_dir/config.json"
  fragment="$pack_dir/scripts/zaly-settings.json"

  if [[ $mode == "check" ]]; then
    [[ -f $config_file ]] || return 1
    local rc=0
    python3 - "$config_file" "$fragment" << 'PY' || rc=$?
import json
import sys
from pathlib import Path

config_path, fragment_path = Path(sys.argv[1]), Path(sys.argv[2])
raw = config_path.read_text(encoding="utf-8") if config_path.exists() else ""
if not raw.strip():
    raise SystemExit(1)
try:
    data = json.loads(raw)
except json.JSONDecodeError as exc:
    print(f"ERROR: {config_path} JSON inválido: {exc}", file=sys.stderr)
    raise SystemExit(2)
if not isinstance(data, dict):
    print(f"{config_path} no contiene un objeto JSON; no se reescribe.", file=sys.stderr)
    raise SystemExit(2)

fragment = json.loads(fragment_path.read_text(encoding="utf-8"))

def merge(base, extra):
    for key, value in extra.items():
        if isinstance(value, dict) and isinstance(base.get(key), dict):
            merge(base[key], value)
        else:
            base[key] = value

merged = json.loads(raw)
merge(merged, fragment)
rendered = json.dumps(merged, indent=2, ensure_ascii=False) + "\n"
raise SystemExit(0 if raw == rendered else 1)
PY
    return "$rc"
  fi

  if [[ $mode == "dry-run" ]]; then
    printf '==> [session-sync] [DRY-RUN] Configuraría zaly para %s.\n' "$profile_user"
    return 0
  fi

  printf '==> [session-sync] Configurando zaly para %s...\n' "$profile_user"
  mkdir -p "$config_dir"

  local tmp_file=""
  tmp_file="$(mktemp "${config_dir}/config.json.tmp.XXXXXX")"

  if ! python3 - "$config_file" "$fragment" > "$tmp_file" << 'PY'
import json
import sys
from pathlib import Path

config_path, fragment_path = Path(sys.argv[1]), Path(sys.argv[2])

data = {}
if config_path.exists() and config_path.read_text(encoding="utf-8").strip():
    data = json.loads(config_path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise SystemExit(f"{config_path} no contiene un objeto JSON; no se reescribe.")

fragment = json.loads(fragment_path.read_text(encoding="utf-8"))


def merge(base, extra):
    for key, value in extra.items():
        if isinstance(value, dict) and isinstance(base.get(key), dict):
            merge(base[key], value)
        else:
            base[key] = value


merge(data, fragment)
print(json.dumps(data, indent=2, ensure_ascii=False))
PY
  then
    rm -f "$tmp_file"
    return 1
  fi

  if [[ -f $config_file ]] && cmp -s "$tmp_file" "$config_file"; then
    printf '==> [session-sync] zaly ya está configurado en %s.\n' "$config_file"
    rm -f "$tmp_file"
    return 0
  fi

  if [[ -f $config_file ]]; then
    chmod --reference="$config_file" "$tmp_file"
  else
    chmod 600 "$tmp_file"
  fi
  mv "$tmp_file" "$config_file"
  printf '==> [session-sync] zaly configurado en %s.\n' "$config_file"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
