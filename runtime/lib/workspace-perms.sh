#!/usr/bin/env bash
# Stage 2 PADRE (b) of onboarding: drift-gated recursive permissions/ACLs on
# $WORKSPACE_DIR and per-repo git settings (core.fileMode=false, gh-resolved
# pointing to origin when remote.upstream.url exists).

set -Eeuo pipefail

# Prints the first detected permission/ACL drift reason on $WORKSPACE_DIR, or
# empty when the entire tree is already converged.
detect_workspace_perm_drift() {
  local top_group="" drift_file="" drift_dir="" acls=""

  top_group="$(stat -c '%G' "$WORKSPACE_DIR" 2> /dev/null || true)"
  if [[ $top_group != "$STORAGE_GROUP" ]]; then
    printf 'grupo raíz no es %s (%s)\n' "$STORAGE_GROUP" "$top_group"
    return 0
  fi

  if ! [[ -g $WORKSPACE_DIR ]]; then
    printf 'setgid ausente en directorio raíz\n'
    return 0
  fi

  acls="$(getfacl -p "$WORKSPACE_DIR" 2> /dev/null || true)"
  if ! grep -q "^default:group:${STORAGE_GROUP}:rwx" <<< "$acls"; then
    printf 'ACL default:group:%s:rwx ausente en directorio raíz\n' "$STORAGE_GROUP"
    return 0
  fi

  drift_file="$(find "$WORKSPACE_DIR" -not -group "$STORAGE_GROUP" -print -quit 2> /dev/null)"
  if [[ -n $drift_file ]]; then
    printf 'archivo o carpeta sin grupo %s: %s\n' "$STORAGE_GROUP" "$drift_file"
    return 0
  fi

  drift_dir="$(find "$WORKSPACE_DIR" -type d -not -perm -2000 -print -quit 2> /dev/null)"
  if [[ -n $drift_dir ]]; then
    printf 'directorio sin bit setgid: %s\n' "$drift_dir"
    return 0
  fi
}

# Stage 2.5: reconciles ownership, modes, and ACLs recursively only when drift
# is detected on $WORKSPACE_DIR.
ensure_workspace_permissions() {
  local drift_reason=""

  if [[ ! -d $WORKSPACE_DIR ]]; then
    log_ok "[✓] ${WORKSPACE_DIR} no existe todavía; se omite reconciliación de permisos."
    return 0
  fi

  drift_reason="$(detect_workspace_perm_drift)"
  if [[ -z $drift_reason ]]; then
    log_ok "[✓] ya los permisos y ACLs en ${WORKSPACE_DIR} son correctos."
    return 0
  fi

  log_change "[CAMBIO] Reconciliando permisos y ACLs en ${WORKSPACE_DIR} (${drift_reason})..."
  CHANGES=$((CHANGES + 1))
  run as_root_for_path "$WORKSPACE_DIR" chown -R "${INVOKING_USER}:${STORAGE_GROUP}" "$WORKSPACE_DIR"
  run as_root_for_path "$WORKSPACE_DIR" find "$WORKSPACE_DIR" -type d -exec chmod g+rwxs {} +
  run as_root_for_path "$WORKSPACE_DIR" find "$WORKSPACE_DIR" -type f -exec chmod g+rw {} +
  run as_root_for_path "$WORKSPACE_DIR" setfacl -R -m "g:${STORAGE_GROUP}:rwx" "$WORKSPACE_DIR"
  run as_root_for_path "$WORKSPACE_DIR" setfacl -R -d -m "g:${STORAGE_GROUP}:rwx" "$WORKSPACE_DIR"
}

# Stage 2.6: ensures core.fileMode=false on sub-repositories (maxdepth 2) and
# pins gh default repo resolution to origin on forks with remote.upstream.url.
ensure_workspace_git_config() {
  local gitdir="" repo_sub="" val="" up_res="" or_res=""
  local fm_changed=false gh_res_changed=false

  if [[ ! -d $WORKSPACE_DIR ]]; then
    return 0
  fi

  if ! command -v git > /dev/null 2>&1; then
    log_err "No se encontró git en el PATH."
    exit 1
  fi

  while IFS= read -r gitdir; do
    [[ -n $gitdir ]] || continue
    repo_sub="$(basename "$(dirname "$gitdir")")"

    val="$(git --git-dir="$gitdir" config --get core.fileMode 2> /dev/null || true)"
    if [[ $val != "false" ]]; then
      log_change "[CAMBIO] Ajustando core.fileMode false en '${repo_sub}'..."
      CHANGES=$((CHANGES + 1))
      fm_changed=true
      run git --git-dir="$gitdir" config core.fileMode false
    fi

    if git --git-dir="$gitdir" config --get remote.upstream.url > /dev/null 2>&1; then
      up_res="$(git --git-dir="$gitdir" config --get remote.upstream.gh-resolved 2> /dev/null || true)"
      or_res="$(git --git-dir="$gitdir" config --get remote.origin.gh-resolved 2> /dev/null || true)"
      if [[ -n $up_res || $or_res != "base" ]]; then
        log_change "[CAMBIO] Fijando repositorio por defecto de gh hacia origin en '${repo_sub}'..."
        CHANGES=$((CHANGES + 1))
        gh_res_changed=true
        if [[ -n $up_res ]]; then
          run git --git-dir="$gitdir" config --unset-all remote.upstream.gh-resolved
        fi
        run git --git-dir="$gitdir" config remote.origin.gh-resolved base
      fi
    fi
  done < <(find "$WORKSPACE_DIR" -maxdepth 2 -name ".git" -type d 2> /dev/null | sort)

  if [[ $fm_changed == "false" ]]; then
    log_ok "[✓] ya core.fileMode está en false en los repositorios del workspace."
  fi
  if [[ $gh_res_changed == "false" ]]; then
    log_ok "[✓] ya gh apunta por defecto a origin en los forks del workspace."
  fi
}
