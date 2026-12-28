#!/usr/bin/env bash
# Log helpers: runtime/lib/log.sh.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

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
log_err "falló"
EOF
assert_stdout "errors stay off stdout" ""
assert_stderr_has "errors go to stderr" "[ERROR] falló"

capture with_runtime << 'EOF'
log_info 'C:\tmp\new'
EOF
assert_stdout "backslashes in a message are printed as written" '[INFO] C:\tmp\new'

scenario="$SANDBOX/colors"
printf '%s\n' 'log_ok "listo"' 'log_err "falló" 2>&1' > "$scenario"
capture script -qec "$(printf '%q ' bash "$TESTS_DIR/lib/with-runtime.sh") < $(printf '%q' "$scenario")" /dev/null
assert_has "a terminal gets the colored ok tag" "$captured_stdout" $'\e[32m[✓]\e[0m listo'
assert_has "a terminal gets the colored error tag" "$captured_stdout" $'\e[31m[ERROR]\e[0m falló'
