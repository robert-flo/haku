#!/usr/bin/env bash
# Stage wrapper for the opt-in google-dev-setup hook (20-google-dev).

set -Eeuo pipefail

google_dev_main() {
  converge_google_dev
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  HAKU_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
  # shellcheck source=runtime/lib/load.sh
  # shellcheck disable=SC1091 # the sourced file is resolved at runtime
  source "$HAKU_ROOT/runtime/lib/load.sh"
  google_dev_main
fi
