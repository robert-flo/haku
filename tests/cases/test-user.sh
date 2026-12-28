#!/usr/bin/env bash
# Invoking user and USER_HOME: runtime/lib/user.sh.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

capture with_runtime << 'EOF'
is_root() { return 1; }
id() { printf 'niri\n'; }
SUDO_USER=alice
get_invoking_user
EOF
assert_stdout "a regular user invokes as themselves, even with SUDO_USER set" "niri"

capture with_runtime << 'EOF'
is_root() { return 0; }
id() { printf 'root\n'; }
SUDO_USER=alice
get_invoking_user
EOF
assert_stdout "root under sudo resolves to the sudo caller" "alice"

capture with_runtime << 'EOF'
is_root() { return 0; }
id() { printf 'root\n'; }
SUDO_USER=root
get_invoking_user
EOF
assert_stdout "root with SUDO_USER=root stays root" "root"

capture with_runtime << 'EOF'
is_root() { return 0; }
id() { printf 'root\n'; }
unset SUDO_USER
get_invoking_user
EOF
assert_stdout "root without SUDO_USER stays root" "root"

capture with_runtime << 'EOF'
getent() { printf 'alice:x:1000:1000::/srv/alice:/bin/bash\n'; }
get_user_home alice
EOF
assert_stdout "USER_HOME comes from the passwd database" "/srv/alice"

capture with_runtime << 'EOF'
getent() { return 2; }
HOME=/srv/fallback
get_user_home alice
EOF
assert_stdout "a user unknown to getent falls back to HOME" "/srv/fallback"

capture with_runtime << 'EOF'
getent() { printf 'alice:x:1000:1000:::/bin/bash\n'; }
unset HOME
get_user_home alice
printf 'resumed\n'
EOF
assert_status "an entry without a home and no HOME aborts" 1
assert_stdout "nothing runs after the missing home" ""
assert_stderr_has "the missing home is reported" "[ERROR] Cannot resolve the home of alice: passwd has no home and HOME is unset."

capture with_runtime << 'EOF'
getent() { printf 'alice:x:1000:1000:::/bin/bash\n'; }
HOME=/srv/fallback
get_user_home alice
EOF
assert_stdout "an entry without a home falls back to HOME" "/srv/fallback"

capture with_runtime << 'EOF'
getent() { return 1; }
get_user_home alice
printf 'resumed\n'
EOF
assert_status "a getent failure aborts" 1
assert_stdout "nothing runs after the getent failure" ""
assert_stderr_has "the getent failure is reported" "[ERROR] getent passwd alice failed with exit 1."

capture with_runtime << 'EOF'
printf '%s\n' "$INVOKING_USER"
EOF
assert_stdout "loading the runtime resolves INVOKING_USER" "$(id -un)"
