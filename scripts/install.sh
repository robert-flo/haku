#!/usr/bin/env bash
# Apply haku system chezmoi first, then the declarative user packs from
# dotfiles/.chezmoidata/profiles.yaml (100% self-contained; rf-dotfiles retired).
set -Eeuo pipefail

HAKU_ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd -P)"
dry_run="${DRY_RUN:-0}"
chezmoi_bin="$(command -v "${CHEZMOI_BIN:-chezmoi}")" || {
  printf '✗ chezmoi was not found: %s\n' "${CHEZMOI_BIN:-chezmoi}" >&2
  exit 1
}
chezmoi_bin="$(realpath -- "$chezmoi_bin")"
# shellcheck disable=SC2034 # read by runtime/lib/config.sh and install-profiles.sh
export CHEZMOI_BIN="$chezmoi_bin" CHEZMOI_EXECUTABLE="${CHEZMOI_EXECUTABLE:-$chezmoi_bin}"
export HAKU_NON_INTERACTIVE=1 GIT_TERMINAL_PROMPT=0
# shellcheck source=runtime/lib/load.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/lib/load.sh"
# shellcheck source=runtime/lib/install-profiles.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/install-profiles.sh"

haku_source_dir="${HAKU_SOURCE_DIR:-}"
role="$DEFAULT_ROLE"
case "$role" in
  padre | hija) ;;
  *)
    printf '✗ invalid role: %s (expected: padre or hija)\n' "$role" >&2
    exit 1
    ;;
esac
export HAKU_ROLE="$role"
haku_config="${HAKU_CHEZMOI_CONFIG:-${HOME}/.config/chezmoi/haku.toml}"
haku_state="${HAKU_CHEZMOI_STATE:-${HOME}/.config/chezmoi/haku-state.boltdb}"

die() {
  printf '%s\n' "$*" >&2
  exit 1
}

if [[ -z $haku_source_dir ]]; then
  die "✗ HAKU_SOURCE_DIR is not set."
fi

if [[ ! -d $haku_source_dir ]]; then
  die "✗ haku source directory does not exist: ${haku_source_dir}"
fi

# chezmoi v2.75.0 accepts a missing --config file and rejects /dev/null
# ("unknown format"). Pass the haku config path even when it is absent.
# Never point these flags at chezmoi.toml or chezmoistate.boltdb.
haku_chezmoi() {
  "$chezmoi_bin" \
    --source "$haku_source_dir" \
    --config "$haku_config" \
    --persistent-state "$haku_state" \
    "$@"
}

case "$dry_run" in
  1 | true) DRY_RUN=true ;;
esac

if [[ $DRY_RUN != "true" && ! -f $haku_config ]]; then
  mkdir -p "$(dirname "$haku_config")"
  printf 'sourceDir = "%s"\n' "$haku_source_dir" > "$haku_config"
fi

apply_args=(apply --force)
if [[ $DRY_RUN == "true" ]]; then
  apply_args+=(--dry-run)
  printf '▶ [dry-run] applying haku (%s) from %s\n' "$role" "$haku_source_dir"
else
  printf '▶ applying haku (%s) from %s\n' "$role" "$haku_source_dir"
fi

haku_chezmoi "${apply_args[@]}" < /dev/null
install_profiles

printf '✓ install complete\n'
