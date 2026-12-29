#!/usr/bin/env bash
# Stage 2 PADRE (c) of onboarding: deduplicated system safe.directory entries
# for $WORKSPACE_DIR and declarative symlinks under $ZROOT/.

set -Eeuo pipefail

# Stage 2.7: deduplicates existing entries in git config --system safe.directory
# and ensures $WORKSPACE_DIR and $WORKSPACE_DIR/* are present.
ensure_git_safe_directories() {
  local -a current_safe=()
  local -A seen_safe=() seen_rewritten=()
  local entry="" req_dir="" safe_entries="" has_dups=false
  local git_sys="${GIT_CONFIG_SYSTEM:-/etc/gitconfig}"

  if ! command -v git > /dev/null 2>&1; then
    log_err "No se encontró git en el PATH."
    exit 1
  fi

  mapfile -t current_safe < <(git -C / config --system --get-all safe.directory 2> /dev/null || true)
  for entry in "${current_safe[@]}"; do
    if [[ -n ${seen_safe["$entry"]:-} ]]; then
      has_dups=true
      break
    fi
    seen_safe["$entry"]=1
  done

  if [[ $has_dups == "true" ]]; then
    log_change "[CAMBIO] Deduplicando entradas en git config --system safe.directory..."
    CHANGES=$((CHANGES + 1))
    run as_root_for_path "$git_sys" git -C / config --system --unset-all safe.directory
    for entry in "${current_safe[@]}"; do
      if [[ -z ${seen_rewritten["$entry"]:-} ]]; then
        seen_rewritten["$entry"]=1
        run as_root_for_path "$git_sys" git -C / config --system --add safe.directory "$entry"
      fi
    done
  else
    log_ok "[✓] ya git config --system safe.directory no contiene duplicados."
  fi

  for req_dir in "$WORKSPACE_DIR" "$WORKSPACE_DIR/*"; do
    safe_entries="$(git -C / config --system --get-all safe.directory 2> /dev/null || true)"
    if grep -qxF -- "$req_dir" <<< "$safe_entries"; then
      log_ok "[✓] ya git config --system safe.directory contiene '${req_dir}'."
    else
      log_change "[CAMBIO] Añadiendo '${req_dir}' a git config --system safe.directory..."
      CHANGES=$((CHANGES + 1))
      run as_root_for_path "$git_sys" git -C / config --system --add safe.directory "$req_dir"
    fi
  done
}

# Stage 2.8: ensures declarative symlinks declared in workspace.symlinks exist
# under $ZROOT/. Never overwrites a real directory.
ensure_workspace_symlinks() {
  local pair="" link_rel="" target_rel="" link_path="" target_path="" cur_target=""

  for pair in "${WORKSPACE_SYMLINKS[@]}"; do
    IFS=$'\t' read -r link_rel target_rel <<< "$pair"
    link_path="${ZROOT}/${link_rel}"
    target_path="${WORKSPACE_DIR}/${target_rel}"

    if [[ ! -e $target_path ]]; then
      if [[ $DRY_RUN == "true" ]]; then
        log_info "[DRY-RUN] Destino del symlink '${target_path}' no existe actualmente."
      else
        log_err "El destino del enlace simbólico '${target_path}' no existe."
        exit 1
      fi
    fi

    if [[ -d $link_path && ! -L $link_path ]]; then
      log_err "La ruta '${link_path}' es un directorio real y no un enlace simbólico. No se sobrescribirá para proteger datos."
      exit 1
    fi

    if [[ -L $link_path ]]; then
      cur_target="$(readlink "$link_path")"
      if [[ $cur_target == "$target_path" ]]; then
        log_ok "[✓] ya el symlink ${link_path} apunta correctamente a ${target_path}."
      else
        log_change "[CAMBIO] Corrigiendo symlink ${link_path} -> ${target_path} (apuntaba a ${cur_target})..."
        CHANGES=$((CHANGES + 1))
        run as_root_for_path "$ZROOT" ln -sfn "$target_path" "$link_path"
      fi
    else
      log_change "[CAMBIO] Creando symlink ${link_path} -> ${target_path}..."
      CHANGES=$((CHANGES + 1))
      run as_root_for_path "$ZROOT" ln -sfn "$target_path" "$link_path"
    fi
  done
}
