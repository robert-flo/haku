#!/usr/bin/env bash
# Repository paths. The entry that loads the runtime sets HAKU_ROOT: bin/haku
# from its own location, a chezmoi entry from CHEZMOI_SOURCE_DIR. Every other
# path derives from it, so the runtime never depends on where a script runs.

set -Eeuo pipefail

HAKU_ROOT="$(cd "${HAKU_ROOT:?the entry must set HAKU_ROOT before loading the runtime}" && pwd -P)"
readonly HAKU_ROOT
readonly HAKU_RUNTIME_DIR="$HAKU_ROOT/runtime"

# Reserved homes of the files that later blocks migrate. Nothing reads them
# yet: the block that migrates each file creates it at this path.
# shellcheck disable=SC2034 # read by the modules that load the runtime
readonly \
  VENDORED_KEY="$HAKU_RUNTIME_DIR/assets/keys/omarchy-personal-repo.pub.asc" \
  FORKHUB_BIN="$HAKU_RUNTIME_DIR/scripts/forkhub" \
  FORKHUB_REPO_CONFS="$HAKU_RUNTIME_DIR/assets/forkhub/repos.d" \
  SECRETS_UNLOCK_BIN="$HAKU_RUNTIME_DIR/scripts/desbloquear-secretos"
