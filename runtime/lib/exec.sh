#!/usr/bin/env bash
# How the runtime executes commands: for real or as a dry run, and as root or
# as the person who invoked it.

set -Eeuo pipefail

# Runs a command, or only prints it when DRY_RUN is true.
run() {
  if [[ $DRY_RUN == "true" ]]; then
    printf '[DRY-RUN] %s\n' "$*"
  else
    "$@"
  fi
}

# Runs a command as root: directly when the runtime already is root, through
# sudo otherwise (a chezmoi entry runs as the person at the keyboard).
as_root() {
  if is_root; then
    "$@"
  else
    sudo "$@"
  fi
}

# Runs a command as the invoking user, with that user's HOME. Root under sudo
# drops back to the caller; anyone else runs the command as is. Both branches
# go through env, so leading VAR=value words work the same way.
as_invoker() {
  if is_root && [[ $INVOKING_USER != "root" ]]; then
    sudo -u "$INVOKING_USER" env HOME="$USER_HOME" "$@"
  else
    env "$@"
  fi
}
