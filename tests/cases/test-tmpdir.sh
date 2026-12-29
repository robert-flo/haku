#!/usr/bin/env bash
# TMPDIR fallback: runtime/lib/tmpdir.sh.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

capture with_runtime << 'EOF'
TMPDIR="$SANDBOX/custom"
configure_tmpdir
printf '%s\n' "$TMPDIR"
EOF
assert_stdout "a custom TMPDIR is kept" "$SANDBOX/custom"

capture with_runtime RF_TMP_ROOT="$SANDBOX/roots/empty" << 'EOF'
TMPDIR=""
configure_tmpdir
bash -c 'printf "%s\n" "$TMPDIR"'
EOF
assert_stdout "an empty TMPDIR moves to RF_TMP_ROOT and is exported" "$SANDBOX/roots/empty"
assert_exists "RF_TMP_ROOT is created" "$SANDBOX/roots/empty"

capture with_runtime RF_TMP_ROOT="$SANDBOX/roots/tmp" << 'EOF'
TMPDIR=/tmp
configure_tmpdir
printf '%s\n' "$TMPDIR"
EOF
assert_stdout "TMPDIR=/tmp moves to RF_TMP_ROOT" "$SANDBOX/roots/tmp"

touch -- "$SANDBOX/blocker"
capture with_runtime RF_TMP_ROOT="$SANDBOX/blocker/tmp" << 'EOF'
TMPDIR=/tmp
configure_tmpdir
printf 'resumed\n'
EOF
assert_status "a root that cannot be created aborts" 1
assert_stdout "nothing runs after the creation failure" ""
assert_stderr_has "the creation failure is reported" "[ERROR] Cannot create the temporary root $SANDBOX/blocker/tmp."

if is_test_root; then
  skip "a root that is not writable aborts" "root can write anywhere"
else
  mkdir -- "$SANDBOX/read-only"
  chmod 555 "$SANDBOX/read-only"
  capture with_runtime RF_TMP_ROOT="$SANDBOX/read-only" << 'EOF'
TMPDIR=""
configure_tmpdir
printf 'resumed\n'
EOF
  chmod 755 "$SANDBOX/read-only"
  assert_status "a root that is not writable aborts" 1
  assert_stderr_has "the read-only root is reported" "[ERROR] The temporary root $SANDBOX/read-only is not writable."
fi

sandbox_data tmp-root storage.yaml > "$SANDBOX/tmp-root.dir" << EOF
storage:
  zroot: /z
  tmp_root: $SANDBOX/roots/from-config
  packaging_state_dir: $SANDBOX/packaging-state
  bin: /usr/bin/shared_dir
  base_packages: [acl, git]
  owner: root
  group: wheel
  mode: "2770"
  monitoring: false
EOF
tmp_root_dir="$(< "$SANDBOX/tmp-root.dir")"
capture with_runtime -u RF_TMP_ROOT HAKU_DATA_DIR="$tmp_root_dir" << 'EOF'
TMPDIR=""
configure_tmpdir
printf '%s\n' "$TMPDIR"
EOF
assert_stdout "an empty TMPDIR moves to the temporary root in the settings file" "$SANDBOX/roots/from-config"
assert_exists "the configured temporary root is created" "$SANDBOX/roots/from-config"

capture with_runtime -u RF_TMP_ROOT HAKU_DATA_DIR="$tmp_root_dir" << 'EOF'
TMPDIR=/tmp
configure_tmpdir
before="$(stat -c %Y "$TMPDIR")"
configure_tmpdir
printf '%s\n' "$TMPDIR" "$before" "$(stat -c %Y "$TMPDIR")"
EOF
assert_stdout "preparing TMPDIR twice keeps the configured root" "$SANDBOX/roots/from-config
$(stat -c %Y "$SANDBOX/roots/from-config")
$(stat -c %Y "$SANDBOX/roots/from-config")"
