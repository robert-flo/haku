#!/usr/bin/env bash
# Loads the haku runtime base: paths, editable settings, configuration, the
# shared functions, then the process setup every command needs. It runs no
# stage.
#
# An entry sets HAKU_ROOT and sources this file. Loading twice is a no-op.

set -Eeuo pipefail

if [[ -v HAKU_RUNTIME_LOADED ]]; then
  return 0
fi

# shellcheck source=runtime/helper/paths.sh
source "${HAKU_ROOT:?the entry must set HAKU_ROOT before loading the runtime}/runtime/helper/paths.sh"

# shellcheck source=runtime/lib/log.sh
source "$HAKU_RUNTIME_DIR/lib/log.sh"
# shellcheck source=runtime/helper/settings.sh
source "$HAKU_RUNTIME_DIR/helper/settings.sh"
# shellcheck source=runtime/helper/constants.sh
source "$HAKU_RUNTIME_DIR/helper/constants.sh"
# shellcheck source=runtime/helper/config.sh
source "$HAKU_RUNTIME_DIR/helper/config.sh"

# shellcheck source=runtime/lib/user.sh
source "$HAKU_RUNTIME_DIR/lib/user.sh"
# shellcheck source=runtime/lib/tmpdir.sh
source "$HAKU_RUNTIME_DIR/lib/tmpdir.sh"
# shellcheck source=runtime/lib/exec.sh
source "$HAKU_RUNTIME_DIR/lib/exec.sh"
# shellcheck source=runtime/lib/cleanup.sh
source "$HAKU_RUNTIME_DIR/lib/cleanup.sh"

configure_tmpdir
resolve_invoking_user
register_cleanup

readonly HAKU_RUNTIME_LOADED=true
