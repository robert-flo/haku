#!/usr/bin/env bash
# Apply haku system chezmoi first, then the declarative user packs from
# dotfiles/.chezmoidata/profiles.yaml (100% self-contained; rf-dotfiles retired).
set -euo pipefail

HAKU_ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd -P)"
# shellcheck source=runtime/helper/paths.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/helper/paths.sh"
# shellcheck source=runtime/lib/log.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/log.sh"
# shellcheck source=runtime/lib/user.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/user.sh"
resolve_invoking_user
# shellcheck source=runtime/lib/config.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/config.sh"
# shellcheck source=runtime/lib/packs.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/packs.sh"

chezmoi_bin="${CHEZMOI_BIN:-chezmoi}"
haku_source_dir="${HAKU_SOURCE_DIR:-}"
# shellcheck disable=SC2034 # read by config_read in runtime/lib/config.sh
CHEZMOI_EXECUTABLE="${CHEZMOI_EXECUTABLE:-$chezmoi_bin}"
config_load
role="$(config_get --env HAKU_ROLE workstation.role)"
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
dry_run="${DRY_RUN:-0}"

die() {
  printf '%s\n' "$*" >&2
  exit 1
}

if [[ -z $haku_source_dir ]]; then
  die "✗ HAKU_SOURCE_DIR is not set."
fi

if ! command -v "$chezmoi_bin" > /dev/null 2>&1; then
  die "✗ chezmoi was not found: ${chezmoi_bin}"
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

if [[ $dry_run != 1 && ! -f $haku_config ]]; then
  mkdir -p "$(dirname "$haku_config")"
  printf 'sourceDir = "%s"\n' "$haku_source_dir" > "$haku_config"
fi

apply_args=(apply --force)
if [[ $dry_run == 1 ]]; then
  apply_args+=(--dry-run)
  printf '▶ [dry-run] applying haku (%s) from %s\n' "$role" "$haku_source_dir"
else
  printf '▶ applying haku (%s) from %s\n' "$role" "$haku_source_dir"
fi

haku_chezmoi "${apply_args[@]}"

if packs_user_declared "$INVOKING_USER"; then
  # shellcheck disable=SC2034 # read by runtime/lib/packs.sh
  DRY_RUN="$([[ $dry_run == 1 ]] && printf 'true' || printf 'false')"
  # shellcheck disable=SC2034 # read by runtime/lib/packs.sh
  CHANGES=0
  packs_apply_user "$INVOKING_USER"
fi

printf '✓ install complete\n'
