#!/usr/bin/env bash
# Repository paths. The entry that loads the runtime sets HAKU_ROOT: bin/haku
# from its own location, a chezmoi entry from CHEZMOI_SOURCE_DIR. Every other
# path derives from it, so the runtime never depends on where a script runs.

set -Eeuo pipefail

HAKU_ROOT="$(cd "${HAKU_ROOT:?the entry must set HAKU_ROOT before loading the runtime}" && pwd -P)"
readonly HAKU_ROOT
# shellcheck disable=SC2034 # read by runtime/lib/load.sh
readonly HAKU_RUNTIME_DIR="$HAKU_ROOT/runtime"
