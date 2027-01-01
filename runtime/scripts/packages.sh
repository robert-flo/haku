#!/usr/bin/env bash
# Stage wrapper for SSoT package reconciliation (hook 08-packages).

set -Eeuo pipefail

packages_main() {
  converge_packages
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  HAKU_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
  # shellcheck source=runtime/lib/load.sh
  # shellcheck disable=SC1091 # the sourced file is resolved at runtime
  source "$HAKU_ROOT/runtime/lib/load.sh"
  packages_main
fi
