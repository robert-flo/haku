#!/usr/bin/env bash
# Loads the haku runtime base: paths, configuration, run state, the shared
# functions, then the process setup every command needs. It runs no stage.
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
# shellcheck source=runtime/helper/config/pacman-repo.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/config/pacman-repo.sh"
# shellcheck source=runtime/helper/config/forkhub.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/config/forkhub.sh"
# shellcheck source=runtime/helper/config/secrets.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/config/secrets.sh"
# shellcheck source=runtime/helper/config/converge.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/config/converge.sh"
# shellcheck source=runtime/helper/config/google-dev.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/config/google-dev.sh"
# shellcheck source=runtime/helper/config/ssh-sync.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/config/ssh-sync.sh"
# shellcheck source=runtime/helper/config/synchub.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/config/synchub.sh"

# shellcheck source=runtime/helper/state.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/helper/state.sh"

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
# shellcheck source=runtime/lib/users.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/users.sh"
# shellcheck source=runtime/lib/regen.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/regen.sh"
# shellcheck source=runtime/lib/workstation-layer01.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/workstation-layer01.sh"
# shellcheck source=runtime/lib/converge-layers.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/converge-layers.sh"
# shellcheck source=runtime/lib/google-dev.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/google-dev.sh"
# shellcheck source=runtime/lib/ssh-sync.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/ssh-sync.sh"
# shellcheck source=runtime/lib/synchub.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/synchub.sh"
# shellcheck source=runtime/lib/system-extras.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/system-extras.sh"
# shellcheck source=runtime/lib/packages.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/packages.sh"
# shellcheck source=runtime/lib/packs.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/packs.sh"
# shellcheck source=runtime/lib/packaging.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/packaging.sh"
# shellcheck source=runtime/lib/bootstrap.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/bootstrap.sh"
# shellcheck source=runtime/lib/forkhub.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/forkhub.sh"
# shellcheck source=runtime/lib/storage.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/storage.sh"
# shellcheck source=runtime/lib/keyring.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/keyring.sh"
# shellcheck source=runtime/lib/pacman-repo.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/pacman-repo.sh"
# shellcheck source=runtime/lib/pacman-hook.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/pacman-hook.sh"
# shellcheck source=runtime/lib/workspace.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/workspace.sh"
# shellcheck source=runtime/lib/workspace-perms.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/workspace-perms.sh"
# shellcheck source=runtime/lib/workspace-links.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/workspace-links.sh"
# shellcheck source=runtime/lib/duos.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/duos.sh"
# shellcheck source=runtime/lib/stack.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/stack.sh"

# shellcheck source=runtime/lib/preflight.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/preflight.sh"
# shellcheck source=runtime/lib/omarchy-dev-link.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/omarchy-dev-link.sh"
# shellcheck source=runtime/lib/omarchy-hija.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/omarchy-hija.sh"
# shellcheck source=runtime/lib/verify.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_RUNTIME_DIR/lib/verify.sh"

configure_tmpdir
register_cleanup

readonly HAKU_RUNTIME_LOADED=true
