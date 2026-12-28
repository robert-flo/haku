#!/usr/bin/env bash
# chezmoi entry: seeds the Omarchy theme state of this user when no theme was
# selected yet, so Omarchy migrations that read it do not fail. It runs after
# the files are applied, on every apply, and does nothing once the state exists.
# chezmoi runs this file from a temporary copy, so the runtime is found through
# CHEZMOI_SOURCE_DIR (dotfiles/), whose parent is the repository root.

set -Eeuo pipefail

HAKU_ROOT="${CHEZMOI_SOURCE_DIR:?run this entry through chezmoi apply}/.."
# shellcheck source=runtime/lib/load.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/lib/load.sh"
# shellcheck source=runtime/scripts/theme.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/scripts/theme.sh"
theme_main
