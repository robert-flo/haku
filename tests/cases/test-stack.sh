#!/usr/bin/env bash
# Stage 2, the agent stack: haku enables the rf-stack-update timer, clones
# haku-subq-setup where stack.yaml says when it is missing, checks convergence
# with bin/check-convergence.sh, and only runs make when there is drift. Stubs
# stand in for systemctl, make, and the convergence script; git is real, against
# a repository inside the sandbox.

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

assert_not_has() {
  local label="$1" haystack="$2" needle="$3"
  if [[ $haystack == *"$needle"* ]]; then
    fail "$label" "did not expect '$needle' in output"
  fi
  pass "$label"
}

if is_test_root; then
  skip "stage 2" "the stack stage refuses to run as root"
  exit 0
fi

stub_dir="$SANDBOX/stub-bin"
calls="$SANDBOX/stack.calls"
timer_state="$SANDBOX/timer.state"
check_state="$SANDBOX/subq-check.state"
origin="$SANDBOX/origin"
mkdir -p -- "$stub_dir" "$origin/bin"
git init --quiet "$origin"

write_check_stub() {
  local dest="$1"
  cat > "$dest" << 'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
state=""
if [[ -n ${STUB_CHECK_STATE:-} && -f $STUB_CHECK_STATE ]]; then
  state="$(< "$STUB_CHECK_STATE")"
fi
case "${STUB_CHECK_MODE:-$state}" in
  converged)
    exit 0
    ;;
  drift | "")
    printf 'drift: target opencode desalineado\n'
    exit 1
    ;;
  error)
    printf 'error: fallo interno del chequeo\n'
    exit 2
    ;;
  *)
    exit "${STUB_CHECK_STATUS:-2}"
    ;;
esac
EOF
  chmod +x "$dest"
}

write_check_stub "$origin/bin/check-convergence.sh"
write_check_stub "$origin/bin/custom-check.sh"
git -C "$origin" add bin/check-convergence.sh bin/custom-check.sh
git -C "$origin" -c user.name=test -c user.email=test@example.invalid commit --quiet -m init

# systemctl reads STUB_TIMER_STATE_FILE when set (stateful mode), otherwise
# answers is-enabled and is-active with STUB_TIMER_STATUS. Every mutating call
# is logged to STUB_CALLS.
cat > "$stub_dir/systemctl" << 'EOF'
#!/usr/bin/env bash
case " $* " in
  *" is-enabled "* | *" is-active "*)
    if [[ -n ${STUB_TIMER_STATE_FILE:-} ]]; then
      [[ -f $STUB_TIMER_STATE_FILE && $(< "$STUB_TIMER_STATE_FILE") == "enabled" ]]
      exit $?
    fi
    exit "${STUB_TIMER_STATUS:-0}"
    ;;
esac
printf 'systemctl %s\n' "$*" >> "$STUB_CALLS"
if [[ -n ${STUB_TIMER_STATE_FILE:-} && " $* " == *" enable "* ]]; then
  printf 'enabled\n' > "$STUB_TIMER_STATE_FILE"
fi
EOF
cat > "$stub_dir/make" << 'EOF'
#!/usr/bin/env bash
printf 'make %s\n' "$*" >> "$STUB_CALLS"
rc="${STUB_MAKE_STATUS:-0}"
if (( rc == 0 )) && [[ -n ${STUB_CHECK_STATE:-} ]]; then
  printf 'converged\n' > "$STUB_CHECK_STATE"
fi
exit "$rc"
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

rm -f -- "$timer_state"
capture stage STUB_TIMER_STATE_FILE="$timer_state" << 'EOF'
enable_stack_update_timer
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "timer run 1 enables an inactive timer" 0
assert_has "timer run 1 reports CHANGES=1" "$captured_stdout" "CHANGES=1"
assert_has "the timer from stack.yaml is enabled and started" "$(< "$calls")" "systemctl --user enable --now rf-stack-update.timer"

capture stage STUB_TIMER_STATE_FILE="$timer_state" << 'EOF'
enable_stack_update_timer
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "timer run 2 converges on the second run" 0
assert_has "timer run 2 reports CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_eq "timer run 2 makes no systemctl enable or start calls" 0 "$(line_count "$calls")"
assert_not_has "timer run 2 prints no [CAMBIO]" "$captured_stdout" "[CAMBIO]"

capture stage STUB_TIMER_STATUS=1 << 'EOF'
DRY_RUN=true
enable_stack_update_timer
EOF
assert_status "a dry run with an inactive timer succeeds" 0
assert_eq "a dry run does not touch the timer" 0 "$(line_count "$calls")"

checkout="$SANDBOX/repos/haku-subq-setup/master"
printf 'drift\n' > "$check_state"
capture stage RF_SUBQ_SETUP_DIR="$checkout" STUB_CHECK_STATE="$check_state" << 'EOF'
run_subq_setup
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "a missing checkout is cloned and installed when check reports drift" 0
assert_exists "the checkout is cloned into RF_SUBQ_SETUP_DIR" "$checkout/.git"
assert_eq "make runs once on missing checkout with drift" 1 "$(line_count "$calls")"
assert_has "make runs the target from stack.yaml in the checkout" "$(< "$calls")" "make -C $checkout install"

# Stateful second-run test for run_subq_setup (existing checkout).
printf 'drift\n' > "$check_state"
capture stage RF_SUBQ_SETUP_DIR="$checkout" STUB_CHECK_STATE="$check_state" << 'EOF'
run_subq_setup
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "subq run 1 with drift succeeds" 0
assert_has "subq run 1 reports CHANGES=1" "$captured_stdout" "CHANGES=1"
assert_has "subq run 1 prints drift output" "$captured_stdout" "target opencode desalineado"
assert_eq "subq run 1 runs make install once" 1 "$(line_count "$calls")"
assert_has "subq run 1 calls make install" "$(< "$calls")" "make -C $checkout install"

capture stage RF_SUBQ_SETUP_DIR="$checkout" STUB_CHECK_STATE="$check_state" << 'EOF'
run_subq_setup
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "subq run 2 converges on the second run" 0
assert_has "subq run 2 reports CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_eq "subq run 2 makes zero make calls" 0 "$(line_count "$calls")"
assert_not_has "subq run 2 prints no [CAMBIO]" "$captured_stdout" "[CAMBIO]"
assert_has "subq run 2 prints [✓]" "$captured_stdout" "[✓]"

# Dry-run when converged must not emit [CAMBIO] or touch CHANGES.
printf 'converged\n' > "$check_state"
capture stage RF_SUBQ_SETUP_DIR="$checkout" STUB_CHECK_STATE="$check_state" << 'EOF'
DRY_RUN=true
run_subq_setup
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "dry run converged succeeds" 0
assert_has "dry run converged keeps CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_not_has "dry run converged prints no [CAMBIO]" "$captured_stdout" "[CAMBIO]"
assert_eq "dry run converged never runs make" 0 "$(line_count "$calls")"

# Dry-run when drift exists must emit [CAMBIO] with drift and not run make.
printf 'drift\n' > "$check_state"
capture stage RF_SUBQ_SETUP_DIR="$checkout" STUB_CHECK_STATE="$check_state" << 'EOF'
DRY_RUN=true
run_subq_setup
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "dry run with drift succeeds" 0
assert_has "dry run with drift increments CHANGES" "$captured_stdout" "CHANGES=1"
assert_has "dry run with drift prints [CAMBIO]" "$captured_stdout" "[CAMBIO]"
assert_has "dry run with drift prints drift detail" "$captured_stdout" "target opencode desalineado"
assert_eq "dry run with drift never runs make" 0 "$(line_count "$calls")"

# Unexpected exit (>=2) from convergence check aborts without running make.
capture stage RF_SUBQ_SETUP_DIR="$checkout" STUB_CHECK_MODE=error << 'EOF'
run_subq_setup
EOF
assert_status "check exit 2 aborts" 2
assert_stderr_has "check exit 2 reports clear error" "Falló el chequeo de convergencia"
assert_eq "check exit 2 never runs make" 0 "$(line_count "$calls")"

# Failed install after drift aborts.
printf 'drift\n' > "$check_state"
capture stage RF_SUBQ_SETUP_DIR="$checkout" STUB_CHECK_STATE="$check_state" STUB_MAKE_STATUS=2 << 'EOF'
run_subq_setup
EOF
assert_status "a failed install aborts" 2

# Missing check script aborts cleanly.
capture stage RF_SUBQ_SETUP_DIR="$checkout" SUBQ_SETUP_CHECK_SCRIPT=bin/does-not-exist.sh << 'EOF'
run_subq_setup
EOF
assert_status "a missing check script aborts" 2
assert_stderr_has "a missing check script is named" "No se encontró el chequeo de convergencia"
assert_eq "a missing check script never runs make" 0 "$(line_count "$calls")"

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
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "a dry run with a missing checkout succeeds" 0
assert_has "a dry run with a missing checkout counts one pending change" "$captured_stdout" "CHANGES=1"
assert_missing "a dry run does not clone" "$SANDBOX/missing"
assert_eq "a dry run does not run make" 0 "$(line_count "$calls")"

custom_checkout="$SANDBOX/custom-repos/subq"
sandbox_data custom-stack stack.yaml > "$SANDBOX/custom-stack.dir" << EOF
stack:
  update_timer: custom-stack.timer
  subq_setup:
    repo: $origin
    dir: $custom_checkout
    make_target: custom-install
    check_script: bin/custom-check.sh
EOF
custom_stack_dir="$(< "$SANDBOX/custom-stack.dir")"

rm -f -- "$calls"
touch -- "$calls"
printf 'drift\n' > "$check_state"
capture with_runtime \
  -u STACK_UPDATE_TIMER -u SUBQ_SETUP_REPO_URL -u RF_SUBQ_SETUP_DIR -u SUBQ_SETUP_TARGET -u SUBQ_SETUP_CHECK_SCRIPT \
  PATH="$stub_dir:$PATH" STUB_CALLS="$calls" STUB_CHECK_STATE="$check_state" HAKU_DATA_DIR="$custom_stack_dir" STUB_TIMER_STATUS=1 << 'EOF'
enable_stack_update_timer
run_subq_setup
EOF
assert_status "custom stack.yaml from sandbox_data runs cleanly" 0
assert_has "custom stack.yaml timer is enabled" "$(< "$calls")" "systemctl --user enable --now custom-stack.timer"
assert_exists "custom stack.yaml repo is cloned into configured dir" "$custom_checkout/.git"
assert_has "custom stack.yaml make target runs in configured dir" "$(< "$calls")" "make -C $custom_checkout custom-install"

sandbox_data missing-stack-timer stack.yaml > "$SANDBOX/missing-stack-timer.dir" << EOF
stack:
  subq_setup:
    repo: $origin
    dir: $custom_checkout
    make_target: install
    check_script: bin/check-convergence.sh
EOF
missing_stack_dir="$(< "$SANDBOX/missing-stack-timer.dir")"

capture stage HAKU_DATA_DIR="$missing_stack_dir" << 'EOF'
printf 'resumed\n'
EOF
assert_status "missing stack.update_timer aborts on load" 1
assert_stderr_has "missing stack setting names the path" "stack.update_timer"
assert_stderr_has "missing stack setting names the file" "stack.yaml"
