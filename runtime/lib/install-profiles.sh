#!/usr/bin/env bash
set -Eeuo pipefail

install_graphical_runtime() {
  local user="$1" uid="$2" session="" type="" runtime="/run/user/$2"

  [[ -S $runtime/bus && $(stat -c %u -- "$runtime/bus") == "$uid" ]] || return 1
  session="$(loginctl show-user "$user" --property=Display --value 2> /dev/null)" || return 1
  [[ -n $session ]] || return 1
  type="$(loginctl show-session "$session" --property=Type --value 2> /dev/null)" || return 1
  [[ $type == "wayland" || $type == "x11" ]] || return 1
  [[ $(loginctl show-session "$session" --property=Active --value 2> /dev/null) == "yes" ]] || return 1
  printf '%s\n' "$runtime"
}

install_packs_as_user() {
  local user="$1" uid="$2" home="$3" runtime="$4" exclude="$5"
  local packs_root="" user_config="" pack=""
  local -a active_packs=() session_env=() identity=()

  packs_require_declared_dirs "$user"
  mapfile -t active_packs < <(packs_list_for_user "$user")
  for pack in "${active_packs[@]}"; do
    if [[ ! $pack =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]*$ ]]; then
      log_err "Nombre de pack inválido: $pack"
      return 1
    fi
  done
  packs_root="$(_packs_root_dir)"
  user_config="$(jq -c --arg user "$user" '
    .profiles as $p | $p.users[$user] as $u | $p.recipes[$u.recipe] as $r
    | {profiles: {users: {($user): $u}, recipes: {($u.recipe): $r}, shells: {($r.shell): $p.shells[$r.shell]}}}
  ' <<< "$HAKU_CONFIG")"
  if [[ -n $runtime ]]; then
    session_env=(XDG_RUNTIME_DIR="$runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/bus")
  fi
  if ((EUID == 0)); then
    identity=(setpriv --reuid "$uid" --regid "$(id -g "$user")" --init-groups)
  else
    identity=(sudo -n -u "$user" -H --)
  fi

  # Stream only the user's sources: disposable accounts cannot read /z.
  tar -cf - -C "$HAKU_ROOT" runtime/lib/log.sh runtime/lib/packs.sh \
    -C "$packs_root" "${active_packs[@]}" | (
      cd /
      # shellcheck disable=SC2016 # executed by Bash after changing identity
      "${identity[@]}" env -i PATH=/usr/bin:/bin HOME="$home" USER="$user" LOGNAME="$user" \
        HAKU_CONFIG="$user_config" HAKU_PACKS_EXCLUDE_SCRIPTS="$exclude" \
        CHEZMOI_BIN="$CHEZMOI_BIN" "${session_env[@]}" bash -c '
        set -Eeuo pipefail
        cd -- "$HOME"
        HAKU_ROOT="$(mktemp -d /tmp/haku-packs.XXXXXXXXXX)"
        trap '\''rm -rf -- "$HAKU_ROOT"'\'' EXIT
        tar -xf - -C "$HAKU_ROOT"
        export HAKU_PACKS_DIR="$HAKU_ROOT"
        source "$HAKU_ROOT/runtime/lib/log.sh"
        source "$HAKU_ROOT/runtime/lib/packs.sh"
        DRY_RUN=false CHANGES=0
        packs_apply_user "$USER"
      '
    )
}

install_user_profile() (
  local user="$1" account="" uid="" home="" runtime="" exclude="${HAKU_PACKS_EXCLUDE_SCRIPTS:-false}"
  local packs=""

  if [[ $user == "alexsh" ]]; then
    _converge_layer01_mode "Perfil alexsh" "--alexsh-only" --admin-user "$INVOKING_USER" --only-user "$user"
    return 0
  fi
  if [[ $DRY_RUN == "true" ]]; then
    packs_require_declared_dirs "$user"
    packs="$(packs_list_for_user "$user" | paste -sd ' ')"
    log_info "[DRY-RUN] Aplicaría packs para ${user}: ${packs:-ninguno}"
    return 0
  fi
  if ! account="$(getent -s files passwd "$user")"; then
    log_err "No se aprovisionó la cuenta local habilitada '${user}'."
    return 1
  fi
  IFS=: read -r _ _ uid _ _ home _ <<< "$account"
  if [[ -z $home || $home == "/" || $uid == "0" ]]; then
    log_err "Cuenta no válida para aplicar packs: $user"
    return 1
  fi

  if ! runtime="$(install_graphical_runtime "$user" "$uid")"; then
    log_info "Sin sesión gráfica para ${user}; se omiten hooks de packs."
    exclude=true
  fi
  if [[ $user == "$INVOKING_USER" && $uid == "$EUID" ]]; then
    if [[ -n $runtime ]]; then
      export XDG_RUNTIME_DIR="$runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/bus"
    else
      unset XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS DISPLAY WAYLAND_DISPLAY
    fi
    HOME="$home" HAKU_PACKS_EXCLUDE_SCRIPTS="$exclude" packs_apply_user "$user"
  else
    install_packs_as_user "$user" "$uid" "$home" "$runtime" "$exclude"
  fi
)

install_profiles() {
  local user="" enabled=""
  local -a users=()
  enabled="$(packs_list_enabled_users)"
  if [[ -n $enabled ]]; then
    mapfile -t users <<< "$enabled"
  fi
  for user in "${users[@]}"; do
    install_user_profile "$user"
  done
  if [[ $DRY_RUN == "true" ]]; then
    log_info "Perfiles habilitados (simulación): ${users[*]:-ninguno}"
  else
    log_ok "Perfiles convergidos: ${users[*]:-ninguno}"
  fi
  packs_report_disabled_users "${DISABLED_USERS[@]}"
}
