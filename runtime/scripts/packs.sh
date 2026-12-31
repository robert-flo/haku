#!/usr/bin/env bash
# CLI wrapper for modular user dotfile packs (show, check, apply).

set -Eeuo pipefail

packs_main() {
  local cmd="${1:-show}"
  shift || true
  local target="${1:-}"

  case "$cmd" in
    show)
      packs_show "${target:-all}"
      ;;
    check)
      packs_check_collisions "${target:-$INVOKING_USER}" "${2:-}"
      ;;
    apply)
      packs_apply_user "${target:-$INVOKING_USER}" "${2:-}"
      ;;
    *)
      log_err "Uso: packs.sh {show [user|all] | check [user] [extra_source] | apply [user] [extra_source]}"
      return 2
      ;;
  esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  HAKU_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
  # shellcheck source=runtime/lib/load.sh
  # shellcheck disable=SC1091 # the sourced file is resolved at runtime
  source "$HAKU_ROOT/runtime/lib/load.sh"
  packs_main "$@"
fi
