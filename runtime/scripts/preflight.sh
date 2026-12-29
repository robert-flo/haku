#!/usr/bin/env bash
# Entry of the make preflight target: runs the Omarchy update as the
# dedicated Omarchy user before make install applies anything.

set -Eeuo pipefail

# The runtime resets DRY_RUN when it loads, so the value make passes is kept
# before loading.
PREFLIGHT_DRY_RUN="${DRY_RUN:-0}"
# shellcheck disable=SC2034 # read by runtime/lib/preflight.sh
readonly PREFLIGHT_DRY_RUN

HAKU_ROOT="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.."
# shellcheck source=runtime/lib/load.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/lib/load.sh"
preflight_main
