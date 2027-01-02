#!/usr/bin/env bash
# ==============================================================================
# cursor-attribution.sh (20-agents)
# Fija attribution.attributeCommitsToAgent=false y attributePRsToAgent=false en
# el cli-config.json de Cursor. Idempotente: no toca el resto del JSON y no
# reescribe el archivo (mantiene inode) si ya está en false.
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

  if ! command -v jq > /dev/null 2>&1; then
    printf '==> [session-sync] Error: jq no está disponible para actualizar %s.\n' "$main_file" >&2
    return 1
  fi

  local -a existing_targets=()
  local candidate="" real="" seen=0 t="" file=""
  for candidate in "$main_file" "$alt_file"; do
    [[ -e $candidate ]] || continue
    real="$(readlink -f "$candidate")"
    seen=0
    for t in "${existing_targets[@]}"; do
      [[ $t == "$real" ]] && seen=1
    done
    ((seen == 1)) || existing_targets+=("$real")
  done

  # Primero se valida todo lo existente: un JSON inválido aborta sin modificar ni crear nada.
  for file in "${existing_targets[@]}"; do
    if ! jq -e 'type == "object"' "$file" > /dev/null 2>&1; then
      printf '==> [session-sync] Error: %s no es un JSON válido (objeto). No se modificó; corregilo a mano y volvé a aplicar.\n' "$file" >&2
      return 1
    fi
    if ! jq -e '(.attribution // {}) | type == "object"' "$file" > /dev/null 2>&1; then
      printf '==> [session-sync] Error: la clave "attribution" de %s no es un objeto. No se modificó; corregila a mano y volvé a aplicar.\n' "$file" >&2
      return 1
    fi
  done

  if [[ $mode == "check" ]]; then
    [[ -e $main_file ]] || return 1
    for file in "${existing_targets[@]}"; do
      jq -e '.attribution.attributeCommitsToAgent == false and .attribution.attributePRsToAgent == false' "$file" > /dev/null 2>&1 || return 1
    done
    return 0
  fi

  if [[ $mode == "dry-run" ]]; then
    printf '==> [session-sync] [DRY-RUN] Verificaría/desactivaría atribución de Cursor para %s.\n' "$target_user"
    return 0
  fi

  printf '==> [session-sync] Desactivando atribución de Cursor para %s...\n' "$target_user"

  mkdir -p "$dot_cursor_dir" "$cursor_config_dir"

  # Cursor lee ~/.cursor/cli-config.json. Si falta (o es un symlink roto), se enlaza
  # al de ~/.config/cursor; si tampoco existe, se crea.
  if [[ ! -e $main_file ]]; then
    [[ -e $alt_file ]] || printf '{}\n' > "$alt_file"
    ln -s -f -r "$alt_file" "$main_file"
  fi

  local -a targets=()
  for candidate in "$main_file" "$alt_file"; do
    [[ -e $candidate ]] || continue
    real="$(readlink -f "$candidate")"
    seen=0
    for t in "${targets[@]}"; do
      [[ $t == "$real" ]] && seen=1
    done
    ((seen == 1)) || targets+=("$real")
  done

  local tmp_file=""
  for file in "${targets[@]}"; do
    if jq -e '.attribution.attributeCommitsToAgent == false and .attribution.attributePRsToAgent == false' "$file" > /dev/null; then
      printf '==> [session-sync] %s ya tiene la atribución desactivada.\n' "$file"
      continue
    fi
    tmp_file="$(mktemp "${file}.tmp.XXXXXX")"
    if ! jq '.attribution = ((.attribution // {}) + {attributeCommitsToAgent: false, attributePRsToAgent: false})' "$file" > "$tmp_file"; then
      rm -f "$tmp_file"
      printf '==> [session-sync] Error: jq falló sobre %s; no se modificó.\n' "$file" >&2
      return 1
    fi
    chmod --reference="$file" "$tmp_file"
    mv "$tmp_file" "$file"
    printf '==> [session-sync] Atribución de Cursor desactivada en %s.\n' "$file"
  done
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
