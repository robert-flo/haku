#!/usr/bin/env bash
set +x
set -Eeuo pipefail

root_dir="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.." && pwd -P)"
# shellcheck source=runtime/lib/remove-user.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$root_dir/runtime/lib/remove-user.sh"

mode="${1:-}"
target="${2:-}"
case "$mode:$#" in
  init:1 | remove:2) ;;
  *) remove_user_error "uso: make remove-user-init | make remove-user USER=<usuario>" ;;
esac
remove_user_require_tty

invoking_user="$(id -un)"
if ((EUID == 0)); then
  invoking_user="${SUDO_USER:-$invoking_user}"
fi
if [[ $mode == "remove" ]]; then
  remove_user_validate_target "$target" "$invoking_user"
fi
if ((EUID != 0)); then
  exec sudo -H -- /usr/bin/bash "$root_dir/runtime/scripts/remove-user.sh" "$@"
fi

export PATH=/usr/bin:/usr/sbin LC_ALL=C
readonly hash_dir=/etc/haku hash_file=/etc/haku/remove-user.hash
if [[ -e $hash_dir || -L $hash_dir ]]; then
  dir_mode="$(stat -c %a -- "$hash_dir")"
  if [[ ! -d $hash_dir || -L $hash_dir || $(stat -c '%u:%g' -- "$hash_dir") != "0:0" ]] ||
    (((8#$dir_mode & 022) != 0)); then
    remove_user_error "$hash_dir debe pertenecer a root:root y no ser escribible por otros."
    exit 1
  fi
elif [[ $mode == "init" ]]; then
  install -d -m 0700 -- "$hash_dir"
fi

if [[ $mode == "init" ]]; then
  remove_user_init_hash "$hash_file"
else
  remove_user_authenticate "$hash_file"
  remove_user_confirm_and_delete "$target"
fi
