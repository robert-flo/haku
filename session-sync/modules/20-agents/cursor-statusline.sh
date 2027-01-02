#!/usr/bin/env bash
# ==============================================================================
# cursor-statusline.sh (20-agents)
# Quita el statusLine legado de cursor-agent en cli-config.json (~/.cursor y
# ~/.config/cursor) únicamente cuando apunta al script que este repo instalaba.
# No crea archivos, no toca otro statusLine y no reescribe si ya no está.
# ==============================================================================
set -Eeuo pipefail

ss_module_run() {
  local mode="${1:-sync}"
  local target_home="${SS_HOME:-$HOME}"
  local target_user="${SS_USER:-${USER:-$(id -un)}}"
  local dot_cursor_dir="$target_home/.cursor"
  local cursor_config_dir="$target_home/.config/cursor"
  local main_file="$dot_cursor_dir/cli-config.json"
  local alt_file="$cursor_config_dir/cli-config.json"

  local -a targets=()
  local candidate="" real="" seen=0 t="" file=""
  for candidate in "$main_file" "$alt_file"; do
    [[ -e $candidate ]] || continue
    real="$(readlink -f "$candidate")"
    seen=0
    for t in "${targets[@]}"; do
      [[ $t == "$real" ]] && seen=1
    done
    ((seen == 1)) || targets+=("$real")
  done

  if ((${#targets[@]} == 0)); then
    if [[ $mode == "sync" ]]; then
      printf '==> [session-sync] No hay cli-config.json de Cursor; nada que retirar.\n'
    fi
    return 0
  fi

  if ! command -v jq > /dev/null 2>&1; then
    printf '==> [session-sync] Error: jq no está disponible para actualizar cli-config.json.\n' >&2
    return 1
  fi

  for file in "${targets[@]}"; do
    if ! jq -e 'type == "object"' "$file" > /dev/null 2>&1; then
      printf '==> [session-sync] Error: %s no es un JSON válido (objeto). No se reescribe.\n' "$file" >&2
      return 1
    fi
  done

  if [[ $mode == "check" ]]; then
    for file in "${targets[@]}"; do
      if jq -e '
        (.statusLine.command | type) == "string"
        and (.statusLine.command | endswith("/.config/cursor/statusline.sh"))
      ' "$file" > /dev/null 2>&1; then
        return 1
      fi
    done
    return 0
  fi

  if [[ $mode == "dry-run" ]]; then
    printf '==> [session-sync] [DRY-RUN] Evaluaría retiro de statusline legado de Cursor para %s.\n' "$target_user"
    return 0
  fi

  printf '==> [session-sync] Retirando statusline de cursor-agent para %s...\n' "$target_user"

  local tmp_file=""
  for file in "${targets[@]}"; do
    if ! jq -e '
      (.statusLine.command | type) == "string"
      and (.statusLine.command | endswith("/.config/cursor/statusline.sh"))
    ' "$file" > /dev/null 2>&1; then
      printf '==> [session-sync] cursor-agent no tiene el statusline de este repo en %s.\n' "$file"
      continue
    fi

    tmp_file="$(mktemp "${file}.tmp.XXXXXX")"
    if ! jq 'del(.statusLine)' "$file" > "$tmp_file"; then
      rm -f "$tmp_file"
      return 1
    fi
    chmod --reference="$file" "$tmp_file"
    mv "$tmp_file" "$file"
    printf '==> [session-sync] Statusline de cursor-agent retirado de %s.\n' "$file"
  done
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
