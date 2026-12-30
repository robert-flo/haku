#!/usr/bin/env bash
# CLI wrapper for make regen-user and make regen-test-users.
set -Eeuo pipefail

HAKU_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=runtime/lib/load.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/lib/load.sh"

case "${1:-}" in
  --batch)
    regen_test_users
    ;;
  "")
    log_err "Uso: regen.sh --batch | <usuario>"
    exit 2
    ;;
  *)
    regen_user "$1"
    ;;
esac
