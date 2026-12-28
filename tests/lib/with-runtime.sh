#!/usr/bin/env bash
# Loads the runtime the way an entry does, then runs the scenario read from
# stdin. Each scenario gets its own process, so its traps and exit status are
# the real ones.

set -Eeuo pipefail

HAKU_ROOT="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.."
# shellcheck source=runtime/lib/load.sh
source "$HAKU_ROOT/runtime/lib/load.sh"

scenario="$(cat)"
eval "$scenario"
