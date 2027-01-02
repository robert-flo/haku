#!/usr/bin/env bash
# ==============================================================================
# agy-statusline.sh (20-agents)
# Garantiza statusLine y colorScheme por defecto ("dark") en
# ~/.gemini/antigravity-cli/settings.json sin pisar el resto de las claves.
# Idempotente: si ya está configurado, no reescribe el archivo (mismo inode).
# ==============================================================================
set -Eeuo pipefail

ss_module_run() {
  local mode="${1:-sync}"
  local target_home="${SS_HOME:-$HOME}"
  local target_user="${SS_USER:-${USER:-$(id -un)}}"
  local config_dir="$target_home/.gemini/antigravity-cli"
  local config_file="$config_dir/settings.json"
  local statusline_script="$target_home/.config/agy/statusline.sh"

  if ! command -v jq > /dev/null 2>&1; then
    printf '==> [session-sync] Error: jq no está disponible para actualizar %s.\n' "$config_file" >&2
    return 1
  fi

  if [[ -f $config_file ]]; then
    if ! jq -e 'type == "object"' "$config_file" > /dev/null 2>&1; then
      printf '==> [session-sync] Error: %s no es un JSON válido (objeto). No se reescribe.\n' "$config_file" >&2
      return 1
    fi
  fi

  local is_converged=false
  if [[ -f $config_file ]] && jq -e --arg cmd "$statusline_script" '
    .statusLine.type == "command"
    and .statusLine.command == $cmd
    and .statusLine.stack_with_default == false
    and (.statusLine.enabled // true) == true
    and (.colorScheme // "") != ""
  ' "$config_file" > /dev/null 2>&1; then
    is_converged=true
  fi

  if [[ $mode == "check" ]]; then
    [[ $is_converged == true ]] && return 0 || return 1
  fi

  if [[ $mode == "dry-run" ]]; then
    printf '==> [session-sync] [DRY-RUN] Verificaría/configuraría agy statusline para %s.\n' "$target_user"
    return 0
  fi

  printf '==> [session-sync] Configurando agy statusline para %s...\n' "$target_user"

  if [[ $is_converged == true ]]; then
    printf '==> [session-sync] agy statusline ya configurado en %s.\n' "$config_file"
    return 0
  fi

  mkdir -p "$config_dir"
  local tmp_file=""
  tmp_file="$(mktemp "${config_dir}/settings.json.tmp.XXXXXX")"

  if [[ ! -f $config_file ]]; then
    if ! jq -n --arg cmd "$statusline_script" \
      '{statusLine: {type: "command", command: $cmd, stack_with_default: false}, colorScheme: "dark"}' > "$tmp_file"; then
      rm -f "$tmp_file"
      return 1
    fi
    chmod 600 "$tmp_file"
    mv "$tmp_file" "$config_file"
    printf '==> [session-sync] agy statusline configurado en %s.\n' "$config_file"
    return 0
  fi

  if ! jq --arg cmd "$statusline_script" \
    '.statusLine = {type: "command", command: $cmd, stack_with_default: false} | .colorScheme //= "dark"' \
    "$config_file" > "$tmp_file"; then
    rm -f "$tmp_file"
    return 1
  fi
  chmod --reference="$config_file" "$tmp_file"
  mv "$tmp_file" "$config_file"
  printf '==> [session-sync] agy statusline configurado en %s.\n' "$config_file"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
