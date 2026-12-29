#!/usr/bin/env bash
# /tmp is a small tmpfs on the workstation, and large clones and builds fill
# it. When TMPDIR is empty or /tmp, the runtime moves it to TMP_ROOT (loaded
# from storage.yaml, with RF_TMP_ROOT as its environment override).
#
# That root is required, not best effort: if it cannot be created or written,
# the run aborts instead of staying on /tmp. On a machine without that root,
# set RF_TMP_ROOT or TMPDIR to a writable directory.

set -Eeuo pipefail

configure_tmpdir() {
  if [[ -n ${TMPDIR:-} && $TMPDIR != "/tmp" ]]; then
    return 0
  fi

  if ! mkdir -p -- "$TMP_ROOT"; then
    log_err "Cannot create the temporary root $TMP_ROOT. Set RF_TMP_ROOT or TMPDIR to a writable directory."
    return 1
  fi

  if [[ ! -w $TMP_ROOT ]]; then
    log_err "The temporary root $TMP_ROOT is not writable. Set RF_TMP_ROOT or TMPDIR to a writable directory."
    return 1
  fi

  export TMPDIR="$TMP_ROOT"
}
