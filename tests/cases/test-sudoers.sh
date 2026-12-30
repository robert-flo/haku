#!/usr/bin/env bash
# Stage 0.1, sudoers: haku passes the users and the sudoers directory to the
# installed workstation-converge duo and counts one change only when the duo
# finds drift. A stub stands in for the duo, so the case runs without it;
# WORKSTATION_CONVERGE_SOURCE_BIN adds a dry run against the real duo.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

# capture and the assertions share these variables. Shellcheck does not follow
# the sourced helper, so declare them here.
captured_stdout=""
# shellcheck disable=SC2034 # read by assert_stderr_has
captured_stderr=""
# shellcheck disable=SC2034 # read by assert_status
captured_status=0

stub_dir="$SANDBOX/stub-bin"
calls="$SANDBOX/converge.calls"
sudo_calls="$SANDBOX/sudo.calls"
mkdir -- "$stub_dir"

# The duo stub logs each call. When STUB_STATE_FILE is set, --check reports
# drift until an apply call creates the state file; otherwise --check answers
# with STUB_CHECK_STATUS.
cat > "$stub_dir/workstation-converge" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_CALLS"
if [[ " $* " == *" --check "* ]]; then
  if [[ -n ${STUB_STATE_FILE:-} ]]; then
    if [[ -f $STUB_STATE_FILE ]]; then
      exit 0
    fi
    exit 1
  fi
  exit "${STUB_CHECK_STATUS:-0}"
fi
if [[ -n ${STUB_STATE_FILE:-} ]]; then
  printf 'converged\n' > "$STUB_STATE_FILE"
fi
exit 0
EOF
# The sudo stub logs the elevation and runs the command as is.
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

line_count() {
  local count=""
  count="$(wc -l < "$1")"
  printf '%s\n' "$((count))"
}

capture stage WORKSTATION_CONVERGE_BIN="$SANDBOX/missing/workstation-converge" << 'EOF'
converge_sudoers "$INVOKING_USER"
EOF
assert_status "a missing duo command aborts" 1
assert_stderr_has "the missing duo command is named" "No se encontró workstation-converge"
assert_eq "a missing duo command is never called" 0 "$(line_count "$calls")"

capture stage STUB_CHECK_STATUS=0 << 'EOF'
converge_sudoers "$INVOKING_USER" alice alice
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "converged sudoers succeeds" 0
assert_has "converged sudoers keeps CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "converged sudoers only runs the check" 1 "$(line_count "$calls")"
check_call="$(< "$calls")"
assert_has "the duo runs sudoers only" "$check_call" "--sudoers-only --non-interactive"
assert_has "the duo gets the users" "$check_call" "--users $(id -un) alice alice"
assert_has "the duo gets SUDOERS_D from the runtime" "$check_call" "--sudoers-dir $SANDBOX/sudoers.d"
assert_has "the duo gets the invoking user as administrator" "$check_call" "--admin-user $(id -un)"
assert_has "the first call only checks" "$check_call" "--check"

capture stage STUB_CHECK_STATUS=1 << 'EOF'
DRY_RUN=true
converge_sudoers "$INVOKING_USER"
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "a dry run with drift succeeds" 0
assert_has "a dry run with drift counts one change" "$captured_stdout" "CHANGES=1"
assert_eq "a dry run with drift does not apply" 1 "$(line_count "$calls")"
assert_eq "a dry run does not elevate" 0 "$(line_count "$sudo_calls")"

capture stage STUB_CHECK_STATUS=1 << 'EOF'
converge_sudoers "$INVOKING_USER"
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "a real run with drift succeeds" 0
assert_has "a real run with drift counts one change" "$captured_stdout" "CHANGES=1"
assert_eq "a real run with drift checks, then applies" 2 "$(line_count "$calls")"
apply_call="$(tail -n 1 "$calls")"
if [[ $apply_call == *"--check"* ]]; then
  fail "the apply call must not carry --check"
fi
pass "the apply call does not carry --check"
if is_test_root; then
  assert_eq "root applies without sudo" 0 "$(line_count "$sudo_calls")"
else
  assert_eq "a non-root run elevates the check and the apply with sudo" 2 "$(line_count "$sudo_calls")"
fi

# Stateful second-run idempotency: run 1 detects drift and applies; run 2 sees
# the converged state written by run 1 and makes zero apply calls.
sudoers_state="$SANDBOX/sudoers.converged"
rm -f -- "$sudoers_state"
capture stage STUB_STATE_FILE="$sudoers_state" << 'EOF'
converge_sudoers "$INVOKING_USER"
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "stateful run 1 with drift succeeds" 0
assert_changes "stateful run 1 counts one change" 1
assert_eq "stateful run 1 checks then applies" 2 "$(count_lines "$calls")"
assert_exists "stateful run 1 records converged state" "$sudoers_state"
state_before="$(stat -c %Y.%N "$sudoers_state")"

capture stage STUB_STATE_FILE="$sudoers_state" << 'EOF'
converge_sudoers "$INVOKING_USER"
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "stateful run 2 after convergence succeeds" 0
assert_changes "stateful run 2 keeps CHANGES at 0" 0
assert_eq "stateful run 2 runs only one check call" 1 "$(count_lines "$calls")"
assert_has "stateful run 2 call is --check" "$(< "$calls")" "--check"
assert_eq "stateful run 2 leaves converged state unchanged" "$state_before" "$(stat -c %Y.%N "$sudoers_state")"

capture stage STUB_CHECK_STATUS=3 << 'EOF'
converge_sudoers "$INVOKING_USER"
EOF
assert_status "a failing check aborts with its exit status" 3
assert_stderr_has "the failing check is reported" "--check falló con exit 3"
assert_eq "a failing check does not apply" 1 "$(line_count "$calls")"

sandbox_data base-users workstation.yaml > "$SANDBOX/base-users.dir" << 'EOF'
workstation:
  role: padre
  bin: /usr/bin/workstation-converge
  admin_group: wheel
  users:
    - base-one
    - base-two
  disposable_users: []
  hardware: false
  amnesic: false
  sddm: false
  sudoers_dir: /etc/sudoers.d
EOF
base_users_dir="$(< "$SANDBOX/base-users.dir")"
entry="$HAKU_ROOT/dotfiles/.chezmoiscripts/00-auth/run_onchange_before_01-sudoers.sh.tmpl"

rm -f -- "$calls"
capture env PATH="$stub_dir:$PATH" STUB_CALLS="$calls" STUB_SUDO_CALLS="$sudo_calls" STUB_CHECK_STATUS=0 \
  WORKSTATION_CONVERGE_BIN="$stub_dir/workstation-converge" HAKU_DATA_DIR="$base_users_dir" \
  CHEZMOI_SOURCE_DIR="$HAKU_ROOT/dotfiles" bash "$entry" < /dev/null
assert_status "the chezmoi entry runs without a terminal or a role" 0
assert_has "the chezmoi entry passes the invoking user and the base users" "$(< "$calls")" \
  "--users $(id -un) base-one base-two"

capture env -u CHEZMOI_SOURCE_DIR bash "$entry" < /dev/null
assert_status "the chezmoi entry outside chezmoi exits 1" 1
assert_stderr_has "the chezmoi entry asks for chezmoi apply" "run this entry through chezmoi apply"

rendered="$(chezmoi --source "$HAKU_ROOT" --config "$SANDBOX/no-chezmoi.toml" execute-template < "$entry")"
settings_hash="$(sha256sum "$HAKU_ROOT/dotfiles/.chezmoidata/workstation.yaml")"
assert_has "the rendered entry carries the hash of workstation.yaml" "$rendered" "workstation.yaml hash: ${settings_hash%% *}"

if [[ -n ${WORKSTATION_CONVERGE_SOURCE_BIN:-} ]]; then
  mkdir -- "$SANDBOX/real-sudoers.d"
  printf '%s\n' '%wheel ALL=(ALL) ALL' > "$SANDBOX/real-sudoers.d/10-installer"
  before="$(find "$SANDBOX/real-sudoers.d" -printf '%P %s %T@\n' | sort)"
  capture with_runtime WORKSTATION_CONVERGE_BIN="$WORKSTATION_CONVERGE_SOURCE_BIN" \
    SUDOERS_D="$SANDBOX/real-sudoers.d" << 'EOF'
DRY_RUN=true
converge_sudoers "$INVOKING_USER"
printf 'CHANGES=%s\n' "$CHANGES"
EOF
  assert_status "the real duo dry run succeeds" 0
  assert_has "the real duo finds the legacy wheel file" "$captured_stdout" "10-installer"
  assert_has "the real duo dry run counts one change" "$captured_stdout" "CHANGES=1"
  assert_eq "the real duo dry run leaves the directory untouched" "$before" \
    "$(find "$SANDBOX/real-sudoers.d" -printf '%P %s %T@\n' | sort)"
else
  skip "dry run against the real duo" "WORKSTATION_CONVERGE_SOURCE_BIN is not set"
fi
