#!/usr/bin/env bash
# Command module for the sudoers stage alone. The chezmoi entry calls it: no
# flags and no role menu. The users are the invoking user plus the base users
# from workstation.yaml. The runtime must already be loaded.

set -Eeuo pipefail

sudoers_main() {
  converge_sudoers "$INVOKING_USER" "${BASE_USERS[@]}"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  HAKU_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
  # shellcheck source=runtime/lib/load.sh
  # shellcheck disable=SC1091
  source "$HAKU_ROOT/runtime/lib/load.sh"
  sudoers_main
fi
