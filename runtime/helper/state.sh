#!/usr/bin/env bash
# Run state of a haku invocation. SKIP_FORK_SYNC keeps its environment switch:
# HAKU_SKIP_FORK_SYNC=1 (or a truthy SKIP_FORK_SYNC) reaches the chezmoi run_
# entries, where no command-line flag can. Every other variable starts clean
# on every load, and later stages set it from their own flags.

set -Eeuo pipefail

case ${HAKU_SKIP_FORK_SYNC:-${SKIP_FORK_SYNC:-false}} in
  1 | true | yes | on) SKIP_FORK_SYNC=true ;;
  *) SKIP_FORK_SYNC=false ;;
esac

# shellcheck disable=SC2034 # read by the modules that load the runtime
declare -g \
  SKIP_FORK_SYNC \
  ROLE="" \
  DRY_RUN=false \
  FULL_CONVERGENCE=false \
  ONLY_USER="" \
  CHANGES=0 \
  PACMAN_CONFIG_CHANGED=false

# shellcheck disable=SC2034 # read by the modules that load the runtime
declare -ga EXTRA_USERS=() CLEANUP_FILES=()
