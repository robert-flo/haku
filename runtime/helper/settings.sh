#!/usr/bin/env bash
# Editable runtime settings. Every configurable value of the runtime lives in
# dotfiles/.chezmoidata/runtime.json, next to the other chezmoi data, and none
# is written in a script. bin/haku runs without chezmoi, so bash reads that
# file itself, through jq. HAKU_CONFIG_FILE points the loader at another file,
# which is how the tests use a sandbox copy.
#
# A missing file, a file that is not valid JSON, or a missing or empty value
# aborts with the name of what is missing.

set -Eeuo pipefail

HAKU_CONFIG_FILE="${HAKU_CONFIG_FILE:-$HAKU_ROOT/dotfiles/.chezmoidata/runtime.json}"
readonly HAKU_CONFIG_FILE

if [[ ! -f $HAKU_CONFIG_FILE ]]; then
  log_err "The runtime settings file $HAKU_CONFIG_FILE does not exist."
  return 1
fi

if ! command -v jq > /dev/null; then
  log_err "jq is required to read the runtime settings file $HAKU_CONFIG_FILE."
  return 1
fi

if ! jq -e 'type == "object"' "$HAKU_CONFIG_FILE" > /dev/null; then
  log_err "The runtime settings file $HAKU_CONFIG_FILE is not a valid JSON object."
  return 1
fi

# setting <jq path> prints one required string, or aborts when it is missing,
# empty, or not a string.
setting() {
  local path="$1"
  local value=""

  if ! value="$(jq -er --arg path "$path" '
    getpath($path | split(".")) | strings | select(length > 0)
  ' "$HAKU_CONFIG_FILE")"; then
    log_err "The runtime setting $path is missing or empty in $HAKU_CONFIG_FILE."
    return 1
  fi
  printf '%s\n' "$value"
}
