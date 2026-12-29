#!/usr/bin/env bash
# Log lines with a tag per kind. Colors only reach a terminal; pipes and files
# get plain text. A message that already starts with its tag keeps one tag.

set -Eeuo pipefail

# print_log <fd> <ansi color> <tag> <message...>
print_log() {
  local fd="$1"
  local color="$2"
  local tag="$3"
  shift 3
  local message="$*"

  if [[ $message == "$tag"* ]]; then
    message="${message#"$tag"}"
    message="${message#"${message%%[![:space:]]*}"}"
  fi

  if [[ -t $fd ]]; then
    printf '\e[%sm%s\e[0m %s\n' "$color" "$tag" "$message" >&"$fd"
  else
    printf '%s %s\n' "$tag" "$message" >&"$fd"
  fi
}

log_info() { print_log 1 34 "[INFO]" "$@"; }
log_ok() { print_log 1 32 "[✓]" "$@"; }
log_change() { print_log 1 33 "[CAMBIO]" "$@"; }
log_warn() { print_log 2 33 "[WARN]" "$@"; }
log_err() { print_log 2 31 "[ERROR]" "$@"; }
