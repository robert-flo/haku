#!/usr/bin/env bash
set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

# shellcheck disable=SC2034 # used by assertions
captured_stdout="" captured_stderr="" captured_status=0
entry="$HAKU_ROOT/runtime/scripts/remove-user.sh"

capture bash "$entry" remove some-user < /dev/null
assert_status "remove-user rejects redirected input" 1
assert_stderr_has "remove-user requires a TTY before escalating" "terminal interactivo"

capture bash "$entry" init < /dev/null
assert_status "remove-user-init is never unattended" 1
assert_stderr_has "remove-user-init requires a TTY" "terminal interactivo"

capture env USER=some-user make -s -C "$HAKU_ROOT" remove-user < /dev/null
assert_status "remove-user rejects a target taken only from the environment" 2
assert_stderr_has "remove-user requires a deliberate USER assignment" "USER=<usuario>"

invoker="$(id -un)"
printf -v command_line '%q %q remove %q' bash "$entry" "$invoker"
capture script -qec "$command_line" /dev/null < /dev/null
assert_status "remove-user rejects self even from a TTY" 1
assert_has "invoking account is explicitly protected" "$captured_stdout" "cuenta protegida: $invoker"

printf -v command_line 'source %q; remove_user_require_tty; remove_user_authenticate %q' \
  "$HAKU_ROOT/runtime/lib/remove-user.sh" "$SANDBOX/missing.hash"
capture script -qec "bash -c $(printf '%q' "$command_line")" /dev/null < /dev/null
assert_status "TTY alone is insufficient without an initialized hash" 1
assert_has "missing hash is reported before a password can be read" "$captured_stdout" "ejecuta make remove-user-init"
