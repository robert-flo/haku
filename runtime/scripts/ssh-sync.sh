#!/usr/bin/env bash
# Stage wrapper for opt-in SSH identity sync (hook 25-ssh-sync).

set -Eeuo pipefail

ssh_sync_main() {
  converge_ssh_sync
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  HAKU_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
  # shellcheck source=runtime/lib/load.sh
  # shellcheck disable=SC1091 # the sourced file is resolved at runtime
  source "$HAKU_ROOT/runtime/lib/load.sh"
  ssh_sync_main
fi
