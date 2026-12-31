#!/usr/bin/env bash
# Stage wrapper for system-extras convergence (hook 35-system-extras).

set -Eeuo pipefail

system_extras_main() {
  converge_system_extras
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  HAKU_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
  # shellcheck source=runtime/lib/load.sh
  # shellcheck disable=SC1091 # the sourced file is resolved at runtime
  source "$HAKU_ROOT/runtime/lib/load.sh"
  system_extras_main
fi
