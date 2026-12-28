#!/usr/bin/env bash
# Temporary paths registered in CLEANUP_FILES are removed when the process
# exits. A path that is already gone is fine. A removal that fails aborts with
# the status of rm, so a leftover never goes unnoticed.

set -Eeuo pipefail

cleanup() {
  local path=""
  for path in "${CLEANUP_FILES[@]}"; do
    rm -rf -- "$path"
  done
}

# Ctrl-C and TERM stop the run instead of resuming it after the cleanup: each
# signal exits with its conventional status, and that exit runs the cleanup once.
register_cleanup() {
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
}
