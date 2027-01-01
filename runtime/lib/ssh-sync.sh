#!/usr/bin/env bash
# Opt-in idempotent sync of the invoking admin user's SSH identity and commit
# signing files into explicitly listed trusted local accounts.
# Never copies to root, the invoking user, guest, sandbox, *-test, *-upstream,
# or any account listed in DISPOSABLE_USERS.

set -Eeuo pipefail

_ssh_sync_is_forbidden_user() {
  local user="$1"
  local d=""

  case "$user" in
    root | "$INVOKING_USER" | *-test)
      return 0
      ;;
  esac
  if [[ -n ${HAKU_CONFIG:-} ]] && jq -e --arg u "$user" '
    (.profiles.users[$u] // null) as $uobj |
    ($uobj != null) and (($uobj.disposable // false) == true or (($uobj.amnesic // "") != ""))
  ' <<< "$HAKU_CONFIG" > /dev/null 2>&1; then
    return 0
  fi
  for d in "${DISPOSABLE_USERS[@]:-}"; do
    if [[ -n $d && $user == "$d" ]]; then
      return 0
    fi
  done
  return 1
}

_ssh_sync_target_home() {
  local user="$1"
  local home_dir=""
  if [[ -n ${SSH_SYNC_HOME_BASE:-} ]]; then
    home_dir="${SSH_SYNC_HOME_BASE%/}/$user"
    [[ -d $home_dir ]] && printf '%s\n' "$home_dir"
    return 0
  fi
  getent passwd "$user" 2> /dev/null | cut -d: -f6
}

_ssh_sync_file_mode() {
  case "$1" in
    id_ed25519) printf '600\n' ;;
    *) printf '644\n' ;;
  esac
}

_ssh_sync_priv() {
  if [[ -n ${SSH_SYNC_HOME_BASE:-} ]]; then
    "$@"
  else
    as_root "$@"
  fi
}

_ssh_sync_hash() {
  local file="$1"
  if [[ -r $file ]]; then
    sha256sum "$file" | awk '{print $1}'
  else
    _ssh_sync_priv sha256sum "$file" | awk '{print $1}'
  fi
}

_ssh_sync_stat_mode() {
  local file="$1"
  if [[ -e $file ]]; then
    stat -c '%a' "$file"
  else
    _ssh_sync_priv stat -c '%a' "$file"
  fi
}

_ssh_sync_copy_user() {
  local user="$1"
  local src_dir="$2"
  local target_home=""
  local dst_dir=""
  local file=""
  local src=""
  local dst=""
  local mode=""
  local src_hash=""
  local dst_hash=""
  local dst_mode=""
  local need_dir=0

  if _ssh_sync_is_forbidden_user "$user"; then
    log_err "ssh-sync rechazado para cuenta prohibida o desechable: '$user'."
    exit 1
  fi

  target_home="$(_ssh_sync_target_home "$user")"
  if [[ -z $target_home ]]; then
    log_warn "Usuario '$user' no existe; omitiendo ssh-sync."
    return 0
  fi
  dst_dir="$target_home/.ssh"

  if ! _ssh_sync_priv test -d "$dst_dir"; then
    need_dir=1
  fi

  for file in "${SSH_SYNC_FILES[@]}"; do
    src="$src_dir/$file"
    [[ -f $src ]] || continue
    dst="$dst_dir/$file"
    mode="$(_ssh_sync_file_mode "$file")"

    src_hash="$(_ssh_sync_hash "$src")"
    dst_hash=""
    dst_mode=""
    if _ssh_sync_priv test -f "$dst"; then
      dst_hash="$(_ssh_sync_hash "$dst")"
      dst_mode="$(_ssh_sync_stat_mode "$dst")"
    fi

    if [[ $src_hash == "$dst_hash" && $dst_mode == "$mode" ]]; then
      continue
    fi

    CHANGES=$((CHANGES + 1))
    if [[ $DRY_RUN == "true" ]]; then
      log_change "Copiaría $file hacia $dst (modo $mode, dueño $user:$user)."
      continue
    fi

    if ((need_dir == 1)); then
      _ssh_sync_priv install -d -m 700 "$dst_dir"
      if [[ -z ${SSH_SYNC_HOME_BASE:-} ]]; then
        _ssh_sync_priv chown "$user:$user" "$dst_dir"
      fi
      need_dir=0
    fi
    _ssh_sync_priv install -m "$mode" "$src" "$dst"
    if [[ -z ${SSH_SYNC_HOME_BASE:-} ]]; then
      _ssh_sync_priv chown "$user:$user" "$dst"
    fi
    log_change "Sincronizado $file en $dst (modo $mode)."
  done
}

converge_ssh_sync() {
  local src_dir="${SSH_SYNC_SRC_DIR:-$USER_HOME/.ssh}"
  local user=""

  [[ ${SSH_SYNC_ENABLED:-false} == "true" ]] || return 0
  ((${#SSH_SYNC_USERS[@]} > 0)) || return 0

  if [[ ! -f $src_dir/id_ed25519 ]]; then
    log_err "No se encontró '$src_dir/id_ed25519'. Ejecutá 'git-setup setup' primero en '$INVOKING_USER'."
    exit 1
  fi

  for user in "${SSH_SYNC_USERS[@]}"; do
    _ssh_sync_copy_user "$user" "$src_dir"
  done

  if ((CHANGES == 0)); then
    log_ok "[✓] Identidad SSH ya sincronizada en los usuarios declarados."
  fi
}
