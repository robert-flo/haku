#!/usr/bin/env bash
# CLI wrapper for modular user dotfile packs (show, check, status, diff,
# lose, managed, safe, apply, morning).

set -Eeuo pipefail

packs_main() {
  local cmd="${1:-show}"
  shift || true
  local target="${1:-}"
  local extra="${2:-}"

  case "$cmd" in
    show)
      packs_show "${target:-all}"
      ;;
    check)
      packs_check_collisions "${target:-$INVOKING_USER}" "$extra"
      ;;
    status)
      packs_status "${target:-$INVOKING_USER}" "$extra"
      ;;
    diff)
      packs_diff "${target:-$INVOKING_USER}" "$extra"
      ;;
    lose)
      packs_lose "${target:-$INVOKING_USER}" "$extra"
      ;;
    managed)
      packs_managed "${target:-$INVOKING_USER}" "$extra"
      ;;
    ignored)
      packs_ignored "${target:-$INVOKING_USER}" "$extra"
      ;;
    reset-scripts)
      packs_reset_onchange_state "${target:-$INVOKING_USER}" "$extra"
      ;;
    safe)
      packs_safe_apply "${target:-$INVOKING_USER}" "$extra"
      ;;
    apply)
      packs_apply_selected "${target:-$INVOKING_USER}" "$extra"
      ;;
    morning)
      packs_morning "${target:-$INVOKING_USER}" "$extra"
      ;;
    *)
      log_err "Uso: packs.sh {show|check|status|diff|lose|managed|ignored|reset-scripts|safe|apply|morning} [user] [pack]"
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
