#!/usr/bin/env bash
# Command execution: runtime/lib/exec.sh.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

capture with_runtime << 'EOF'
DRY_RUN=true
run touch -- "$SANDBOX/dry"
EOF
assert_stdout "a dry run prints the command" "[DRY-RUN] touch -- $SANDBOX/dry"
assert_missing "a dry run does not execute the command" "$SANDBOX/dry"

capture with_runtime << 'EOF'
run touch -- "$SANDBOX/real"
EOF
assert_stdout "a real run prints nothing of its own" ""
assert_exists "a real run executes the command" "$SANDBOX/real"

capture with_runtime << 'EOF'
run false
printf 'resumed\n'
EOF
assert_status "a failing command aborts the run" 1
assert_stdout "nothing runs after the failing command" ""

capture with_runtime << 'EOF'
is_root() { return 1; }
sudo() { printf 'sudo was called\n'; }
as_invoker GREETING=hola printenv GREETING
EOF
assert_stdout "a regular user runs the command directly, through env" "hola"

capture with_runtime << 'EOF'
is_root() { return 0; }
sudo() { printf 'sudo %s\n' "$*"; }
INVOKING_USER=alice
USER_HOME=/srv/alice
as_invoker id -un
EOF
assert_stdout "root drops back to the invoking user with that HOME" "sudo -u alice env HOME=/srv/alice id -un"

capture with_runtime << 'EOF'
is_root() { return 0; }
sudo() { printf 'sudo was called\n'; }
INVOKING_USER=root
as_invoker GREETING=hola printenv GREETING
EOF
assert_stdout "root invoked as root runs the command directly" "hola"
