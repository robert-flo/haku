#!/usr/bin/env bash
# Command module for opt-in workstation-converge layers (01-07).
# Can be sourced by the chezmoi entry or executed directly via `make converge` / `make audit`.
set -Eeuo pipefail

converge_layers_main() {
  converge_hardware
  converge_amnesic
  converge_sddm
  converge_all_layers
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  HAKU_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
  # shellcheck source=runtime/lib/load.sh
  # shellcheck disable=SC1091 # the sourced file is resolved at runtime
  source "$HAKU_ROOT/runtime/lib/load.sh"
  converge_layers_main
fi
