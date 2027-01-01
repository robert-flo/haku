#!/usr/bin/env bash
set -Eeuo pipefail

remove_user_error() {
  printf 'remove-user: %s\n' "$*" >&2
  return 1
}

remove_user_require_tty() {
  if [[ -t 0 && -t 1 ]] && { : < /dev/tty; } 2> /dev/null; then
    return 0
  fi
  remove_user_error "se requiere un terminal interactivo; no se acepta entrada redirigida."
}

remove_user_read_secret() {
  local -n secret="$1"
  local prompt="$2"

  IFS= read -rs -p "$prompt" secret < /dev/tty || return 1
  printf '\n' >&2
  [[ -n $secret ]] || remove_user_error "la contraseña no puede estar vacía."
}

remove_user_init_hash() (
  local path="$1" password="" repeated="" temp=""

  if [[ -e $path || -L $path ]]; then
    remove_user_error "ya existe $path; no se sobrescribirá."
    return 1
  fi
  remove_user_read_secret password "Nueva contraseña independiente de sudo: "
  remove_user_read_secret repeated "Repite la contraseña: "
  if [[ $password != "$repeated" ]]; then
    remove_user_error "las contraseñas no coinciden."
    return 1
  fi
  umask 077
  temp="$(mktemp -- "${path}.XXXXXXXXXX")"
  trap 'rm -f -- "$temp"' EXIT
  printf '%s\n' "$password" | openssl passwd -6 -stdin > "$temp"
  ln -T -- "$temp" "$path"
  printf 'Contraseña configurada en %s (0600).\n' "$path"
)

remove_user_authenticate() {
  local path="$1" stored="" password="" salt="" attempt=""
  local pattern='^[$]6[$]([A-Za-z0-9./]{1,16})[$][A-Za-z0-9./]{86}$'

  if [[ ! -f $path || -L $path ]]; then
    remove_user_error "falta $path; ejecuta make remove-user-init."
    return 1
  fi
  if [[ $(stat -c '%u:%g:%a' -- "$path") != "0:0:600" ]]; then
    remove_user_error "$path debe pertenecer a root:root y tener modo 0600."
    return 1
  fi
  stored="$(< "$path")"
  if [[ ! $stored =~ $pattern ]]; then
    remove_user_error "$path no contiene un hash sha512-crypt válido."
    return 1
  fi
  salt="${BASH_REMATCH[1]}"
  remove_user_read_secret password "Contraseña de remove-user: " || return 1
  attempt="$(printf '%s\n' "$password" | openssl passwd -6 -salt "$salt" -stdin)"
  [[ $attempt == "$stored" ]] || remove_user_error "contraseña incorrecta."
}

remove_user_validate_target() {
  local user="$1" invoker="$2"
  if [[ ! $user =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]; then
    remove_user_error "nombre de usuario local inválido."
  elif [[ $user == "$invoker" || $user == "root" ]]; then
    remove_user_error "cuenta protegida: $user."
  fi
}

remove_user_check_home() {
  local user="$1" uid="$2" home="$3" mounted="" mounts=""

  if [[ ! $uid =~ ^[0-9]+$ ]] || ((uid < 1000 || uid == 65534 || uid == ${SUDO_UID:-0})); then
    remove_user_error "UID protegido: $uid."
    return 1
  fi
  if [[ $home != "/home/$user" || $(realpath -m -- "$home") != "$home" ]] ||
    ! awk -F: -v uid="$uid" -v home="$home" '
      $3 == uid || $6 == home { count++ } END { exit(count != 1) }
    ' /etc/passwd; then
    remove_user_error "HOME no canónico o cuenta compartida: $home."
    return 1
  fi
  if [[ -e $home ]]; then
    if [[ ! -d $home || $(stat -c %u -- "$home") != "$uid" ]]; then
      remove_user_error "HOME no pertenece a la cuenta: $home."
      return 1
    fi
  fi
  mounts="$(findmnt --noheadings --raw --output TARGET)" || return 1
  while IFS= read -r mounted; do
    if [[ $mounted == "$home" || $mounted == "$home/"* ]]; then
      remove_user_error "desmonta $mounted antes de eliminar la cuenta."
      return 1
    fi
  done <<< "$mounts"
}

remove_user_stop_linger() {
  local user="$1" uid="$2" sessions="" status=0

  sessions="$(loginctl show-user "$uid" --property=Sessions --value 2> /dev/null)" || status=$?
  if [[ -n $sessions ]]; then
    remove_user_error "cierra las sesiones de ${user} antes de eliminar la cuenta."
    return 1
  fi
  if ((status != 0)) && [[ -e /run/user/$uid || -e /var/lib/systemd/linger/$user ]]; then
    remove_user_error "no se pudo comprobar el estado de sesión de ${user}."
    return 1
  fi
  loginctl disable-linger "$user"
  if [[ -d /run/user/$uid ]]; then
    systemctl stop "user@${uid}.service"
  fi
  status=0
  pgrep -u "$uid" > /dev/null || status=$?
  if ((status != 1)); then
    remove_user_error "${user} aún tiene procesos en ejecución."
    return 1
  fi
}

remove_user_delete_subvolume() {
  local path="$1"
  [[ -e $path ]] || return 0
  if [[ ! -d $path || -L $path ]] || ! btrfs subvolume delete -- "$path"; then
    remove_user_error "no se pudo eliminar el subvolumen $path."
    return 1
  fi
}

remove_user_confirm_and_delete() {
  local user="$1" account="" uid="" home="" usage="" confirmation=""
  local golden="/home/.sandbox-golden"

  account="$(getent -s files passwd "$user")" || {
    remove_user_error "no existe la cuenta local $user."
    return 1
  }
  IFS=: read -r _ _ uid _ _ home _ <<< "$account"
  remove_user_check_home "$user" "$uid" "$home"

  if [[ -d $home ]]; then
    usage="$(du -shx -- "$home")"
    printf 'HOME a eliminar: %s\n' "$usage"
  else
    printf 'HOME a eliminar: %s (no existe)\n' "$home"
  fi
  if [[ $user == "sandbox" && -d $golden && ! -L $golden ]]; then
    usage="$(du -shx -- "$golden")"
    printf 'Plantilla Btrfs a eliminar: %s (puede compartir bloques con HOME)\n' "$usage"
  fi
  printf 'Esto elimina la cuenta %s y sus archivos (incluido el estado de packs).\n' "$user"
  IFS= read -r -p "Escribe ${user} para confirmar: " confirmation < /dev/tty || return 1
  if [[ $confirmation != "$user" ]]; then
    remove_user_error "eliminación cancelada."
    return 1
  fi

  remove_user_stop_linger "$user" "$uid"
  remove_user_check_home "$user" "$uid" "$home"
  if [[ $user == "sandbox" ]]; then
    systemctl disable --now sandbox-btrfs-boot-reset.service
    if [[ -d $home ]] && btrfs subvolume show "$home" > /dev/null 2>&1; then
      remove_user_delete_subvolume "$home"
    fi
    remove_user_delete_subvolume "$golden"
  fi
  userdel -r -- "$user"
  rm -f -- "/etc/sudoers.d/04_${user}" "/etc/sudoers.d/zz_04_${user}"
  rm -f -- "/var/lib/workstation-converge/home-seeds/${user}.tar"
  if [[ $user == "guest" ]]; then
    rm -f -- /etc/sudoers.d/99_guest-deny
  fi
  printf 'Cuenta %s eliminada.\n' "$user"
}
