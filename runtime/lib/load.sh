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
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "${HAKU_ROOT:?the entry must set HAKU_ROOT before loading the runtime}/runtime/helper/paths.sh"

# shellcheck source=runtime/lib/log.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/log.sh"
# shellcheck source=runtime/lib/user.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/user.sh"
resolve_invoking_user

# shellcheck source=runtime/lib/config.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/config.sh"
config_load

# shellcheck source=runtime/helper/config/storage.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/config/storage.sh"
# shellcheck source=runtime/helper/config/workspace.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/config/workspace.sh"
# shellcheck source=runtime/helper/config/workstation.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/config/workstation.sh"
# shellcheck source=runtime/helper/config/duos.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/config/duos.sh"
# shellcheck source=runtime/helper/config/bootstrap.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/config/bootstrap.sh"
# shellcheck source=runtime/helper/config/stack.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/config/stack.sh"
# shellcheck source=runtime/helper/config/omarchy-preflight.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/config/omarchy-preflight.sh"

# shellcheck source=runtime/helper/settings.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/settings.sh"
# shellcheck source=runtime/helper/constants.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/constants.sh"
# shellcheck source=runtime/helper/config.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/config.sh"

# shellcheck source=runtime/lib/tmpdir.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/tmpdir.sh"
# shellcheck source=runtime/lib/exec.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/exec.sh"
# shellcheck source=runtime/lib/cleanup.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/cleanup.sh"
# shellcheck source=runtime/lib/sudoers.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/sudoers.sh"
# shellcheck source=runtime/lib/bootstrap.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/bootstrap.sh"
# shellcheck source=runtime/lib/duos.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/duos.sh"
# shellcheck source=runtime/lib/stack.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/stack.sh"

# shellcheck source=runtime/lib/preflight.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/preflight.sh"

configure_tmpdir
register_cleanup

readonly HAKU_RUNTIME_LOADED=true
