#!/usr/bin/env bash
# Who invoked the runtime. Under sudo that is the sudo caller, not root, so
# files land in the home of the person at the keyboard.

set -Eeuo pipefail

is_root() {
  ((EUID == 0))
}

get_invoking_user() {
  if is_root && [[ -n ${SUDO_USER:-} && $SUDO_USER != "root" ]]; then
    printf '%s\n' "$SUDO_USER"
  else
    id -un
  fi
}

# Home from the passwd database. A user the database does not know (getent
# exit 2), or an entry without a home, falls back to HOME. If HOME is also
# unset or empty, the lookup aborts. Any other getent failure aborts.
get_user_home() {
  local user="$1"
  local entry=""
  local home=""
  local status=0

  entry="$(getent passwd "$user")" || status=$?
  if ((status != 0 && status != 2)); then
    log_err "getent passwd $user failed with exit $status."
    return "$status"
  fi

  IFS=: read -r _ _ _ _ _ home _ <<< "$entry"
  if [[ -n $home ]]; then
    printf '%s\n' "$home"
    return 0
  fi
  if [[ -n ${HOME:-} ]]; then
    printf '%s\n' "$HOME"
    return 0
  fi
  log_err "Cannot resolve the home of $user: passwd has no home and HOME is unset."
  return 1
}

resolve_invoking_user() {
  INVOKING_USER="$(get_invoking_user)"
  # shellcheck disable=SC2034 # read by as_invoker in runtime/lib/exec.sh
  USER_HOME="$(get_user_home "$INVOKING_USER")" || return 1
}
