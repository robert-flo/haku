#!/usr/bin/env bash
# /tmp is a small tmpfs on the workstation, and large clones and builds fill
# it. When TMPDIR is empty or /tmp, the runtime moves it to RF_TMP_ROOT, or to
# TMP_ROOT from the editable settings file when RF_TMP_ROOT is unset.
#
# That root is required, not best effort: if it cannot be created or written,
# the run aborts instead of staying on /tmp. On a machine without that root,
# set RF_TMP_ROOT or TMPDIR to a writable directory.

set -Eeuo pipefail

configure_tmpdir() {
  local tmp_root="${RF_TMP_ROOT:-$TMP_ROOT}"

  if [[ -n ${TMPDIR:-} && $TMPDIR != "/tmp" ]]; then
    return 0
  fi

  if ! mkdir -p -- "$tmp_root"; then
    log_err "Cannot create the temporary root $tmp_root. Set RF_TMP_ROOT or TMPDIR to a writable directory."
    return 1
  fi

  if [[ ! -w $tmp_root ]]; then
    log_err "The temporary root $tmp_root is not writable. Set RF_TMP_ROOT or TMPDIR to a writable directory."
    return 1
  fi

  export TMPDIR="$tmp_root"
}
