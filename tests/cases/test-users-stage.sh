#!/usr/bin/env bash
# Stage 0.0a, users: haku passes BASE_USERS and DISPOSABLE_USERS to
# workstation-converge --users-only before 01-sudoers, counting one change
# only when --check reports drift.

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
calls="$SANDBOX/users-converge.calls"
sudo_calls="$SANDBOX/users-sudo.calls"
mkdir -p -- "$stub_dir"

cat > "$stub_dir/workstation-converge" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_CALLS"
if [[ " $* " == *" --check "* ]]; then
  if [[ -n ${STUB_STATE_FILE:-} ]]; then
    [[ -f $STUB_STATE_FILE ]] && exit 0
    exit 1
  fi
  exit "${STUB_CHECK_STATUS:-0}"
fi
if [[ -n ${STUB_STATE_FILE:-} ]]; then
  printf 'converged\n' > "$STUB_STATE_FILE"
fi
exit 0
EOF
cat > "$stub_dir/sudo" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_SUDO_CALLS"
exec "$@"
EOF
chmod +x "$stub_dir/workstation-converge" "$stub_dir/sudo"

stage() {
  rm -f -- "$calls" "$sudo_calls"
  touch -- "$calls" "$sudo_calls"
  with_runtime PATH="$stub_dir:$PATH" STUB_CALLS="$calls" STUB_SUDO_CALLS="$sudo_calls" \
    WORKSTATION_CONVERGE_BIN="$stub_dir/workstation-converge" "$@"
}

# 1. Empty user list: no-op, CHANGES=0, duo never invoked
capture stage << 'EOF'
converge_users
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "empty users list is a no-op" 0
assert_changes "empty users list keeps CHANGES at 0" 0
assert_eq "empty users list does not call duo" 0 "$(count_lines "$calls")"

# 2. Missing duo aborts
capture stage WORKSTATION_CONVERGE_BIN="$SANDBOX/missing/workstation-converge" << 'EOF'
converge_users alice
EOF
assert_status "missing duo aborts" 1
assert_stderr_has "missing duo is reported" "No se encontró workstation-converge"

# 3. Converged users keep CHANGES=0 and pass --users-only + --disposable-users
capture stage STUB_CHECK_STATUS=0 << 'EOF'
DISPOSABLE_USERS=(disp-one)
converge_users alice bob
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "converged users succeed" 0
assert_changes "converged users keep CHANGES at 0" 0
assert_eq "converged users only run check" 1 "$(count_lines "$calls")"
check_call="$(< "$calls")"
assert_has "duo runs --users-only --non-interactive" "$check_call" "--users-only --non-interactive"
assert_has "duo receives --users" "$check_call" "--users alice bob"
assert_has "duo receives --disposable-users" "$check_call" "--disposable-users disp-one"
assert_has "duo receives --check" "$check_call" "--check"

# 4. Dry run with drift increments CHANGES without applying or elevating
capture stage STUB_CHECK_STATUS=1 << 'EOF'
DRY_RUN=true
converge_users alice
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "dry-run with drift succeeds" 0
assert_changes "dry-run with drift counts 1 change" 1
assert_eq "dry-run does not apply" 1 "$(count_lines "$calls")"
assert_eq "dry-run does not elevate" 0 "$(count_lines "$sudo_calls")"

# 5. Stateful second-run idempotency: run 1 applies, run 2 has CHANGES=0
users_state="$SANDBOX/users.converged"
rm -f -- "$users_state"
capture stage STUB_STATE_FILE="$users_state" << 'EOF'
converge_users alice
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "stateful run 1 succeeds" 0
assert_changes "stateful run 1 counts 1 change" 1
assert_eq "stateful run 1 checks then applies" 2 "$(count_lines "$calls")"

capture stage STUB_STATE_FILE="$users_state" << 'EOF'
converge_users alice
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "stateful run 2 succeeds" 0
assert_changes "stateful run 2 keeps CHANGES at 0" 0
assert_eq "stateful run 2 runs only check" 1 "$(count_lines "$calls")"
assert_has "stateful run 2 call is --check" "$(< "$calls")" "--check"

# 6. Failing check aborts with its exit status
capture stage STUB_CHECK_STATUS=4 << 'EOF'
converge_users alice
EOF
assert_status "failing check aborts with exit 4" 4
assert_stderr_has "failing check is reported" "--users-only --check falló con exit 4"

# 7. Chezmoi entry renders workstation.yaml hash and runs before 01-sudoers
entry="$HAKU_ROOT/dotfiles/.chezmoiscripts/00-auth/run_onchange_before_00a-users.sh.tmpl"
rendered="$(chezmoi --source "$HAKU_ROOT" --config "$SANDBOX/no-chezmoi.toml" execute-template < "$entry")"
settings_hash="$(sha256sum "$HAKU_ROOT/dotfiles/.chezmoidata/workstation.yaml")"
assert_has "entry carries workstation.yaml hash" "$rendered" "workstation.yaml hash: ${settings_hash%% *}"

capture env -u CHEZMOI_SOURCE_DIR bash "$entry" < /dev/null
assert_status "entry outside chezmoi exits 1" 1
assert_stderr_has "entry asks for chezmoi apply" "run this entry through chezmoi apply"
