#!/usr/bin/env bash
# chezmoi entry: loads the haku runtime base and finishes.
# Running on every `chezmoi apply` is intentional: this script is read-only and
# produces no mutations or persistent state. chezmoi runs this file from a
# temporary copy, so the runtime is found through CHEZMOI_SOURCE_DIR
# (dotfiles/), whose parent is the repository root.

set -Eeuo pipefail

HAKU_ROOT="${CHEZMOI_SOURCE_DIR:?run this entry through chezmoi apply}/.."
# shellcheck source=runtime/lib/load.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/lib/load.sh"
