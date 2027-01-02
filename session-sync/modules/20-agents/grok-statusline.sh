#!/usr/bin/env bash
# ==============================================================================
# grok-statusline.sh (20-agents)
# Deja [ui.status_line] en ~/.grok/config.toml apuntando a ~/.grok/statusline.sh
# sin borrar el resto del archivo. Idempotente (mismo inode si ya converge).
# Omitido para usuarios disposable (guest, sandbox, etc.).
# ==============================================================================
set -Eeuo pipefail

ss_module_run() {
  local mode="${1:-sync}"
  local target_home="${SS_HOME:-$HOME}"
  local target_user="${SS_USER:-${USER:-$(id -un)}}"
  local is_disposable="${SS_DISPOSABLE:-false}"

  if [[ $is_disposable == "true" || $target_user == "guest" || $target_user == "sandbox" ]]; then
    if [[ $mode == "sync" ]]; then
      printf '==> [session-sync] Statusline de Grok omitido para %s.\n' "$target_user"
    fi
    return 0
  fi

  local grok_dir="$target_home/.grok"
  local config="$grok_dir/config.toml"

  if ! command -v python3 > /dev/null 2>&1; then
    printf '==> [session-sync] Error: python3 no está disponible para configurar Grok statusline.\n' >&2
    return 1
  fi

  if [[ $mode == "check" ]]; then
    [[ -f $config ]] || return 1
    python3 - "$config" check << 'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
section = (
    "[ui.status_line]\n"
    'type = "command"\n'
    'command = "~/.grok/statusline.sh"\n'
    "refresh_interval = 300\n"
)
text = path.read_text(encoding="utf-8") if path.exists() else ""
kept = []
skip = False
for line in text.splitlines(keepends=True):
    stripped = line.lstrip()
    if stripped.startswith("[ui.status_line]"):
        skip = True
        continue
    if skip and stripped.startswith("[") and not stripped.startswith("[ui.status_line]"):
        skip = False
    if not skip:
        kept.append(line)
body = "".join(kept).rstrip()
new = f"{body}\n\n{section}" if body else section
current = text if text.endswith("\n") or text == "" else text + "\n"
raise SystemExit(0 if (path.exists() and current == new) else 1)
PY
    return $?
  fi

  if [[ $mode == "dry-run" ]]; then
    printf '==> [session-sync] [DRY-RUN] Configuraría statusline de Grok para %s.\n' "$target_user"
    return 0
  fi

  printf '==> [session-sync] Configurando statusline de Grok para %s...\n' "$target_user"
  mkdir -p "$grok_dir"

  python3 - "$config" << 'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
section = (
    "[ui.status_line]\n"
    'type = "command"\n'
    'command = "~/.grok/statusline.sh"\n'
    "refresh_interval = 300\n"
)
text = path.read_text(encoding="utf-8") if path.exists() else ""
kept = []
skip = False
for line in text.splitlines(keepends=True):
    stripped = line.lstrip()
    if stripped.startswith("[ui.status_line]"):
        skip = True
        continue
    if skip and stripped.startswith("[") and not stripped.startswith("[ui.status_line]"):
        skip = False
    if not skip:
        kept.append(line)
body = "".join(kept).rstrip()
new = f"{body}\n\n{section}" if body else section
current = text if text.endswith("\n") or text == "" else text + "\n"
if path.exists() and current == new:
    print(f"==> [session-sync] Statusline de Grok ya configurado en {path}.")
    raise SystemExit(0)
mode = path.stat().st_mode if path.exists() else 0o644
tmp = path.with_name(path.name + ".tmp")
tmp.write_text(new, encoding="utf-8")
tmp.chmod(mode)
tmp.replace(path)
print(f"==> [session-sync] Statusline de Grok configurado en {path}.")
PY
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
