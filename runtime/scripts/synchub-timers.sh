#!/usr/bin/env bash
# Stage wrapper for synchub timer auto-enable (hook 30-synchub-timers).

set -Eeuo pipefail

synchub_timers_main() {
  converge_synchub_timers
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  HAKU_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
  # shellcheck source=runtime/lib/load.sh
  # shellcheck disable=SC1091 # the sourced file is resolved at runtime
  source "$HAKU_ROOT/runtime/lib/load.sh"
  synchub_timers_main
fi
