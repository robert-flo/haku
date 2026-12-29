#!/usr/bin/env bash
# Temporary path cleanup: runtime/lib/cleanup.sh.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

mkdir -- "$SANDBOX/dir"
touch -- "$SANDBOX/file" "$SANDBOX/dir/inner"
capture with_runtime << 'EOF'
CLEANUP_FILES=("$SANDBOX/file" "$SANDBOX/dir" "$SANDBOX/never-created")
EOF
assert_status "a clean exit with a missing path succeeds" 0
assert_missing "the registered file is removed on exit" "$SANDBOX/file"
assert_missing "the registered directory is removed on exit" "$SANDBOX/dir"

touch -- "$SANDBOX/after-failure"
capture with_runtime << 'EOF'
CLEANUP_FILES=("$SANDBOX/after-failure")
false
EOF
assert_status "a failed step aborts" 1
assert_missing "the cleanup still runs after a failed step" "$SANDBOX/after-failure"

if is_test_root; then
  skip "a deletion that fails aborts the run" "root ignores directory permissions"
else
  mkdir -- "$SANDBOX/locked"
  touch -- "$SANDBOX/locked/kept" "$SANDBOX/next"
  chmod 555 "$SANDBOX/locked"
  capture with_runtime << 'EOF'
CLEANUP_FILES=("$SANDBOX/locked/kept" "$SANDBOX/next")
EOF
  chmod 755 "$SANDBOX/locked"
  assert_status "a deletion that fails aborts the run" 1
  assert_stderr_has "the failed deletion is reported" "Permission denied"
  assert_exists "the cleanup stops at the first failed deletion" "$SANDBOX/next"
fi

touch -- "$SANDBOX/interrupted"
capture with_runtime << 'EOF'
CLEANUP_FILES=("$SANDBOX/interrupted")
kill -INT "$$"
touch -- "$SANDBOX/resumed"
EOF
assert_status "INT stops the run" 130
assert_missing "INT runs the cleanup" "$SANDBOX/interrupted"
assert_missing "the run does not resume after INT" "$SANDBOX/resumed"

touch -- "$SANDBOX/terminated"
capture with_runtime << 'EOF'
CLEANUP_FILES=("$SANDBOX/terminated")
kill -TERM "$$"
touch -- "$SANDBOX/resumed"
EOF
assert_status "TERM stops the run" 143
assert_missing "TERM runs the cleanup" "$SANDBOX/terminated"
assert_missing "the run does not resume after TERM" "$SANDBOX/resumed"

# Double load and second cleanup run leave no residual mutations.
touch -- "$SANDBOX/double-cleanup"
capture with_runtime << 'EOF'
CLEANUP_FILES=("$SANDBOX/double-cleanup")
cleanup
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/lib/cleanup.sh"
register_cleanup
cleanup
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "double load and repeated cleanup succeed" 0
assert_changes "double load and repeated cleanup keep CHANGES at 0" 0
assert_missing "double cleanup leaves registered path absent" "$SANDBOX/double-cleanup"
