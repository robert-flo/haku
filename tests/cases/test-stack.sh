#!/usr/bin/env bash
# Stage 2, the agent stack: haku enables the rf-stack-update timer, clones
# haku-subq-setup where runtime.json says when it is missing, and runs its
# install target. Stubs stand in for systemctl and make; git is real, against a
# repository inside the sandbox.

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

line_count() {
  local count=""
  count="$(wc -l < "$1")"
  printf '%s\n' "$((count))"
}

if is_test_root; then
  skip "stage 2" "the stack stage refuses to run as root"
  exit 0
fi

stub_dir="$SANDBOX/stub-bin"
calls="$SANDBOX/stack.calls"
origin="$SANDBOX/origin"
mkdir -- "$stub_dir"
git init --quiet "$origin"
git -C "$origin" -c user.name=test -c user.email=test@example.invalid commit --quiet --allow-empty -m init

# systemctl answers is-enabled and is-active with STUB_TIMER_STATUS and logs
# every other call.
cat > "$stub_dir/systemctl" << 'EOF'
#!/usr/bin/env bash
case " $* " in
  *" is-enabled "* | *" is-active "*) exit "${STUB_TIMER_STATUS:-0}" ;;
esac
printf 'systemctl %s\n' "$*" >> "$STUB_CALLS"
EOF
cat > "$stub_dir/make" << 'EOF'
#!/usr/bin/env bash
printf 'make %s\n' "$*" >> "$STUB_CALLS"
exit "${STUB_MAKE_STATUS:-0}"
EOF
chmod +x "$stub_dir"/*

stage() {
  rm -f -- "$calls"
  touch -- "$calls"
  with_runtime PATH="$stub_dir:$PATH" STUB_CALLS="$calls" SUBQ_SETUP_REPO_URL="$origin" "$@"
}

capture stage STUB_TIMER_STATUS=0 << 'EOF'
enable_stack_update_timer
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "an active timer succeeds" 0
assert_has "an active timer keeps CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "an active timer is left alone" 0 "$(line_count "$calls")"

capture stage STUB_TIMER_STATUS=1 << 'EOF'
enable_stack_update_timer
EOF
assert_status "an inactive timer is enabled" 0
assert_has "the timer from runtime.json is enabled and started" "$(< "$calls")" "systemctl --user enable --now rf-stack-update.timer"

capture stage STUB_TIMER_STATUS=1 << 'EOF'
DRY_RUN=true
enable_stack_update_timer
EOF
assert_status "a dry run with an inactive timer succeeds" 0
assert_eq "a dry run does not touch the timer" 0 "$(line_count "$calls")"

checkout="$SANDBOX/repos/haku-subq-setup/master"
capture stage RF_SUBQ_SETUP_DIR="$checkout" << 'EOF'
run_subq_setup
EOF
assert_status "a missing checkout is cloned and installed" 0
assert_exists "the checkout is cloned into RF_SUBQ_SETUP_DIR" "$checkout/.git"
assert_eq "make runs once" 1 "$(line_count "$calls")"
assert_has "make runs the target from runtime.json in the checkout" "$(< "$calls")" "make -C $checkout install"

capture stage RF_SUBQ_SETUP_DIR="$checkout" STUB_MAKE_STATUS=2 << 'EOF'
run_subq_setup
EOF
assert_status "a failed install aborts" 2

mkdir -p -- "$SANDBOX/not-a-checkout"
capture stage RF_SUBQ_SETUP_DIR="$SANDBOX/not-a-checkout" << 'EOF'
run_subq_setup
EOF
assert_status "a directory that is not a checkout aborts" 1
assert_stderr_has "the bad directory is named" "no es un checkout de git"
assert_eq "make never runs on a bad directory" 0 "$(line_count "$calls")"

capture stage RF_SUBQ_SETUP_DIR="$SANDBOX/missing" << 'EOF'
DRY_RUN=true
run_subq_setup
EOF
assert_status "a dry run with a missing checkout succeeds" 0
assert_missing "a dry run does not clone" "$SANDBOX/missing"
assert_eq "a dry run does not run make" 0 "$(line_count "$calls")"
