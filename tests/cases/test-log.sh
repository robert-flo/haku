#!/usr/bin/env bash
# Log helpers: runtime/lib/log.sh.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

# capture and the assertions share this variable. Shellcheck does not follow
# the sourced helper, so declare it here.
captured_stdout=""

capture with_runtime << 'EOF'
log_info "hola"
log_ok "listo"
log_change "pacman.conf"
EOF
assert_stdout "without a terminal the tags are plain" $'[INFO] hola\n[✓] listo\n[CAMBIO] pacman.conf'

capture with_runtime << 'EOF'
log_ok "[✓] listo"
log_change "[CAMBIO]   pacman.conf"
EOF
assert_stdout "a message that already has its tag keeps one tag" $'[✓] listo\n[CAMBIO] pacman.conf'

capture with_runtime << 'EOF'
log_warn "advertencia"
EOF
assert_stdout "warnings stay off stdout" ""
assert_stderr_has "warnings go to stderr" "[WARN] advertencia"

capture with_runtime << 'EOF'
log_warn "[WARN]   advertencia"
EOF
assert_stderr_has "a warning that already has its tag keeps one tag" "[WARN] advertencia"

capture with_runtime << 'EOF'
log_err "falló"
EOF
assert_stdout "errors stay off stdout" ""
assert_stderr_has "errors go to stderr" "[ERROR] falló"

capture with_runtime << 'EOF'
log_info 'C:\tmp\new'
EOF
assert_stdout "backslashes in a message are printed as written" '[INFO] C:\tmp\new'

scenario="$SANDBOX/colors"
printf '%s\n' 'log_ok "listo"' 'log_warn "aviso" 2>&1' 'log_err "falló" 2>&1' > "$scenario"
capture script -qec "$(printf '%q ' bash "$TESTS_DIR/lib/with-runtime.sh") < $(printf '%q' "$scenario")" /dev/null
assert_has "a terminal gets the colored ok tag" "$captured_stdout" $'\e[32m[✓]\e[0m listo'
assert_has "a terminal gets the colored warn tag" "$captured_stdout" $'\e[33m[WARN]\e[0m aviso'
assert_has "a terminal gets the colored error tag" "$captured_stdout" $'\e[31m[ERROR]\e[0m falló'
