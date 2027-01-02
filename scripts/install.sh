#!/usr/bin/env bash
# shellcheck disable=SC2030,SC2031 # install-stages.sh isolates stage env in subshells
# Apply haku Plane 1 system stages, then the 100% declarative user packs from
# dotfiles/.chezmoidata/profiles.yaml (0 imperative hooks in chezmoi).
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
# shellcheck source=runtime/scripts/install-stages.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/scripts/install-stages.sh"
# shellcheck source=runtime/lib/install-profiles.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/install-profiles.sh"

haku_source_dir="${HAKU_SOURCE_DIR:-$HAKU_ROOT}"
role="$DEFAULT_ROLE"
case "$role" in
  padre | hija) ;;
  *)
    printf '✗ invalid role: %s (expected: padre or hija)\n' "$role" >&2
    exit 1
    ;;
esac
export HAKU_ROLE="$role"

die() {
  printf '%s\n' "$*" >&2
  exit 1
}

if [[ ! -d $haku_source_dir ]]; then
  die "✗ haku source directory does not exist: ${haku_source_dir}"
fi

case "$dry_run" in
  1 | true) DRY_RUN=true ;;
  *) DRY_RUN=false ;;
esac
export DRY_RUN

if [[ $DRY_RUN == "true" ]]; then
  printf '▶ [dry-run] applying haku (%s) from %s\n' "$role" "$haku_source_dir"
else
  printf '▶ applying haku (%s) from %s\n' "$role" "$haku_source_dir"
fi

install_system_stages
install_profiles

printf '✓ install complete\n'
