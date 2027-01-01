#!/usr/bin/env bash
# Editable configuration of haku: one small file per domain in
# dotfiles/.chezmoidata/. chezmoi merges those files into its template data,
# and the runtime reads that same merge, once, through chezmoi. A template and
# a bash stage therefore never disagree about a value.
#
# A path is <domain>.<key>..., the path a template uses:
#   config_get workstation.admin_group   <->   {{ .workstation.admin_group }}
#
# Each file owns one top-level key, its own name with - written as _:
# workstation.yaml owns workstation, omarchy-preflight.yaml owns
# omarchy_preflight. A file that writes into another domain aborts the load
# instead of merging into it silently.

set -Eeuo pipefail

HAKU_DATA_DIR="${HAKU_DATA_DIR:-$HAKU_ROOT/dotfiles/.chezmoidata}"
readonly HAKU_DATA_DIR

# A value is a non-empty string or a boolean, on one line. Numbers are refused
# because YAML rewrites them: 0.10 becomes 0.1 and 014 becomes 12.
# shellcheck disable=SC2016 # jq source, expanded by jq
readonly CONFIG_JQ='
  def value: select(type == "string" or type == "boolean") | tostring
    | select(length > 0 and (test("[\t\n]") | not));
  def valid: [value] != [];
  def at($path): getpath($path | split("."));
'

config_fail() {
  log_err "haku config: $*"
  return 1
}

# config_read prints {files, data}: each data file with its top-level keys,
# and the merged data without chezmoi's own .chezmoi entry.
config_read() {
  local chezmoi="${CHEZMOI_EXECUTABLE:-chezmoi}"

  command -v jq > /dev/null || config_fail "jq is required." || return 1
  command -v "$chezmoi" > /dev/null ||
    config_fail "chezmoi is required (sudo pacman -S --needed chezmoi)." || return 1
  [[ -d $HAKU_DATA_DIR && ${HAKU_DATA_DIR##*/} == ".chezmoidata" ]] ||
    config_fail "$HAKU_DATA_DIR is not a .chezmoidata directory." || return 1

  # --config names a file that does not exist, so a personal chezmoi config
  # and its [data] never reach the merge.
  HOME="${HOME:-$USER_HOME}" "$chezmoi" --source "${HAKU_DATA_DIR%/*}" \
    --config "$(mktemp -u --suffix=.toml)" execute-template < "$HAKU_RUNTIME_DIR/lib/config-data.tmpl"
}

# config_load reads the data once, checks that each file owns only its own
# domain, and keeps the result in HAKU_CONFIG and HAKU_CONFIG_FILES.
config_load() {
  local raw="" trespass=""

  raw="$(config_read)" || config_fail "cannot read $HAKU_DATA_DIR." || return 1
  # shellcheck disable=SC2016 # jq source, expanded by jq
  trespass="$(jq -r '
    .files | to_entries[] | select(.key | startswith(".") | not)
    | (.key | sub("\\.[^.]+$"; "") | gsub("-"; "_")) as $domain
    | select(.value != [$domain])
    | "\(.key) must hold only the key \($domain), not: \(.value | join(", "))"
  ' <<< "$raw")"
  [[ -z $trespass ]] || config_fail "$trespass" || return 1

  HAKU_CONFIG="$(jq -c '.data' <<< "$raw")"
  # shellcheck disable=SC2016 # jq source, expanded by jq
  HAKU_CONFIG_FILES="$(jq -c '.files | with_entries(select(.value != []) | {key: .value[0], value: .key})' <<< "$raw")"
  readonly HAKU_CONFIG HAKU_CONFIG_FILES
}

# config_file <path> names the file that owns the domain of path.
config_file() {
  # shellcheck disable=SC2016 # jq source, expanded by jq
  jq -r --arg domain "${1%%.*}" '.[$domain] // "\($domain | gsub("_"; "-")).yaml (missing)"' <<< "$HAKU_CONFIG_FILES"
}

config_query() {
  jq -er --arg path "$1" "$CONFIG_JQ $2" "${@:3}" <<< "$HAKU_CONFIG"
}

config_profile_users() {
  local selection="$1"
  jq -r --arg selection "$selection" '
    (.profiles.users // {}) | to_entries[]
    | select(if $selection == "disabled" then .value.enabled == false
      else .value.enabled == true and
        (if $selection == "base" then .value.disposable != true
         elif $selection == "disposable" then .value.disposable == true
         elif $selection == "linger" then .value.linger == true
         else true end)
      end)
    | .key
  ' <<< "$HAKU_CONFIG"
}

config_profile_filter_legacy() {
  jq -r '
    (.profiles.users // {}) as $users
    | $ARGS.positional[] as $user
    | select(($users | has($user) | not) or $users[$user].enabled == true)
    | $user
  ' --args "$@" <<< "$HAKU_CONFIG"
}

# config_get [--env NAME] <path> prints one required value. A set, non-empty
# NAME wins, but the file must still hold the value.
config_get() {
  local env_name="" value=""

  if [[ $1 == "--env" ]]; then
    env_name="$2"
    shift 2
  fi
  # shellcheck disable=SC2016 # jq source, expanded by jq
  value="$(config_query "$1" 'at($path) | value')" ||
    config_fail "$1 is missing or empty in $(config_file "$1"); write numbers in quotes." || return 1
  if [[ -n $env_name && -n ${!env_name:-} ]]; then
    value="${!env_name}"
  fi
  printf '%s\n' "$value"
}

# config_path [--env NAME] <path> <anchor> resolves a path value: absolute as
# written, ~/... under the home of the invoking user, anything else under anchor.
config_path() {
  local anchor="${!#}"
  local value=""

  value="$(config_get "${@:1:$#-1}")" || return 1
  case $value in
    /*) ;;
    \~/*) value="$USER_HOME/${value:2}" ;;
    *) value="$anchor/$value" ;;
  esac
  printf '%s\n' "$value"
}

# config_array <array> <path> [field...] fills a global array from a list.
# Without fields each item is a value. With fields each item is a record, and
# each element holds its fields joined by tabs. An empty list is valid.
config_array() {
  local -n config_array_out="$1"
  local path="$2"
  local rows=""
  shift 2

  # shellcheck disable=SC2016 # jq source, expanded by jq
  rows="$(config_query "$path" '
    at($path) | arrays as $list | $ARGS.positional as $fields
    | if $fields == [] then select(all($list[]; valid)) | $list[] | value
      else select(all($list[]; type == "object" and all(.[$fields[]]; valid)))
        | $list[] | [.[$fields[]] | value] | join("\t")
      end
  ' --args "$@")" || [[ $(config_query "$path" 'at($path) | arrays | length') == 0 ]] ||
    config_fail "$path is missing or is not a list of ${*:-values} in $(config_file "$path")." || return 1

  # shellcheck disable=SC2034 # the caller's array, through the nameref
  config_array_out=()
  if [[ -n $rows ]]; then
    # shellcheck disable=SC2034 # the caller's array, through the nameref
    mapfile -t config_array_out <<< "$rows"
  fi
}
