#!/usr/bin/env bash
# Command module for the sudoers stage alone. The chezmoi entry calls it: no
# flags and no role menu. The users are the invoking user plus the base users
# from workstation.yaml. The runtime must already be loaded.

set -Eeuo pipefail

sudoers_main() {
  converge_sudoers "$INVOKING_USER" "${BASE_USERS[@]}"
}
