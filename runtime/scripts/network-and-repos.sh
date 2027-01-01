#!/usr/bin/env bash
# Stage wrapper for early network/repo convergence (IPv4 preference + [linuxmobile]).

set -Eeuo pipefail

network_and_repos_main() {
  converge_network_and_repos
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  HAKU_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
  # shellcheck source=runtime/lib/load.sh
  # shellcheck disable=SC1091 # the sourced file is resolved at runtime
  source "$HAKU_ROOT/runtime/lib/load.sh"
  network_and_repos_main
fi
