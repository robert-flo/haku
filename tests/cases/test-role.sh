#!/usr/bin/env bash
# Role selection: flags, a missing terminal, and the interactive menu.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

haku="$HAKU_ROOT/bin/haku"

capture "$haku" --dry-run < /dev/null
assert_status "a missing role without a terminal exits 1" 1
assert_stderr_has "the missing role is reported" "no hay una terminal"
assert_stdout "a missing role does not start onboarding" ""

capture with_runtime << 'EOF'
source "$HAKU_ROOT/runtime/scripts/onboard.sh"
parse_args --hijas
select_role
printf '%s\n' "$ROLE"
EOF
assert_stdout "a role flag skips the menu" "hija"

run_menu() {
  local answers="$1"
  local output="$SANDBOX/menu.out"
  local status=0
  printf '%s' "$answers" | script -qefc "\"$haku\" --dry-run" "$output" > /dev/null || status=$?
  captured_status=$status
  captured_stdout="$(< "$output")"
  captured_stderr="$captured_stdout"
}

run_menu $'1\n'
assert_status "menu choice 1 selects padre" 0
assert_has "menu choice 1 reports PADRE" "$captured_stdout" "PADRE"

run_menu $'2\n'
assert_status "menu choice 2 selects hija" 0
assert_has "menu choice 2 reports HIJA" "$captured_stdout" "HIJA"

run_menu $'9\n2\n'
assert_status "an invalid menu choice asks again" 0
assert_has "an invalid menu choice is reported" "$captured_stdout" "Opción no válida"
assert_has "the next valid menu choice is accepted" "$captured_stdout" "HIJA"
