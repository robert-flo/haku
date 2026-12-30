#!/usr/bin/env bash
# Wrapper tests for runtime/lib/regen.sh and runtime/scripts/regen.sh.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

# shellcheck disable=SC2034 # read by assert_has
captured_stdout=""
# shellcheck disable=SC2034 # read by assert_stderr_has
captured_stderr=""
# shellcheck disable=SC2034 # read by assert_status
captured_status=0

stub_dir="$SANDBOX/stub-bin"
calls="$SANDBOX/regen.calls"
sudo_calls="$SANDBOX/regen-sudo.calls"
mkdir -p -- "$stub_dir"

cat > "$stub_dir/workstation-regen-user" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_CALLS"
exit 0
EOF
cat > "$stub_dir/sudo" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_SUDO_CALLS"
exec "$@"
EOF
chmod +x "$stub_dir/workstation-regen-user" "$stub_dir/sudo"

stage() {
  rm -f -- "$calls" "$sudo_calls"
  touch -- "$calls" "$sudo_calls"
  with_runtime PATH="$stub_dir:$PATH" STUB_CALLS="$calls" STUB_SUDO_CALLS="$sudo_calls" \
    WORKSTATION_REGEN_BIN="$stub_dir/workstation-regen-user" "$@"
}

# 1. Missing user aborts with exit 2
capture stage << 'EOF'
regen_user
EOF
assert_status "regen_user without user exits 2" 2

# 2. Missing binary aborts with exit 1
capture stage WORKSTATION_REGEN_BIN="$SANDBOX/missing/workstation-regen-user" << 'EOF'
regen_user alice
EOF
assert_status "regen_user with missing binary exits 1" 1
assert_stderr_has "missing binary is named" "No se encontró workstation-regen-user"

# 3. Single user dry-run forwards --dry-run, --force, --skip-builds, --reprovision-cmd without sudo
capture stage << 'EOF'
DRY_RUN=true
FORCE=1
SKIP_BUILDS=1
REPROVISION_CMD=/bin/true
DISPOSABLE_USERS=(disp-a disp-b)
regen_user alice
EOF
assert_status "regen_user dry-run succeeds" 0
call_line="$(< "$calls")"
assert_has "regen_user passes --admin-user" "$call_line" "--admin-user $(id -un)"
assert_has "regen_user passes --dry-run" "$call_line" "--dry-run"
assert_has "regen_user passes --force" "$call_line" "--force"
assert_has "regen_user passes --skip-builds" "$call_line" "--skip-builds"
assert_has "regen_user passes --reprovision-cmd" "$call_line" "--reprovision-cmd /bin/true"
assert_has "regen_user passes --disposable-users" "$call_line" "--disposable-users disp-a disp-b"
assert_has "regen_user passes target user" "$call_line" "alice"
assert_eq "regen_user dry-run does not elevate" 0 "$(count_lines "$sudo_calls")"

# 4. Batch with empty disposable_users is a clean no-op
capture stage << 'EOF'
DISPOSABLE_USERS=()
regen_test_users
EOF
assert_status "regen_test_users with empty list succeeds" 0
assert_eq "regen_test_users with empty list skips binary" 0 "$(count_lines "$calls")"

# 5. Batch with disposable_users forwards --batch and --disposable-users
capture stage << 'EOF'
DRY_RUN=true
DISPOSABLE_USERS=(guest sandbox)
regen_test_users
EOF
assert_status "regen_test_users dry-run succeeds" 0
batch_line="$(< "$calls")"
assert_has "regen_test_users passes --batch" "$batch_line" "--batch"
assert_has "regen_test_users passes --disposable-users" "$batch_line" "--disposable-users guest sandbox"
