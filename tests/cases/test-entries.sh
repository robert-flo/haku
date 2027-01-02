#!/usr/bin/env bash
# Permanent CI guard for Ola 2 (#58 / #70):
#   1. `find dotfiles -name 'run_*' -o -name '.chezmoiscripts*'` returns 0 results.
#   2. Negative tests prove the guard explicitly fails when any `run_*` hook or
#      `.chezmoiscripts*` path is introduced anywhere under `dotfiles/`.
#   3. `HAKU_PACKS_EXCLUDE_SCRIPTS` has 0 references in active code (`runtime/`,
#      `make/`, `scripts/`, `dotfiles/`, `session-sync/`).
#   4. `runtime/scripts/install-stages.sh` resolves every Plane 1 stage script.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

# shellcheck disable=SC2034
captured_stdout="" captured_stderr="" captured_status=0

verify_pure_dotfiles_dir() {
  local target_dir="$1"
  local hits=""
  hits="$(find "$target_dir" \( -name 'run_*' -o -name '.chezmoiscripts*' \))"
  if [[ -n $hits ]]; then
    printf 'ERROR: forbidden imperative chezmoi hooks found under %s:\n%s\n' "$target_dir" "$hits" >&2
    return 1
  fi
  return 0
}

# 1. Real repository `dotfiles/` has 0 `run_*` and 0 `.chezmoiscripts*`
capture verify_pure_dotfiles_dir "$HAKU_ROOT/dotfiles"
assert_status "dotfiles/ contains 0 run_* hooks and 0 .chezmoiscripts entries" 0
assert_stdout "pure dotfiles check prints nothing on clean tree" ""

# 2. Negative tests: guard explicitly fails if a run_* or .chezmoiscripts* is added
mkdir -p "$SANDBOX/bad-run/packs/10-cli"
: > "$SANDBOX/bad-run/packs/10-cli/run_after_sneaky.sh"
capture verify_pure_dotfiles_dir "$SANDBOX/bad-run"
assert_status "guard fails explicitly when run_* hook is added to dotfiles/" 1
assert_stderr_has "guard names forbidden run_* hook" "run_after_sneaky.sh"

mkdir -p "$SANDBOX/bad-scripts/.chezmoiscripts"
: > "$SANDBOX/bad-scripts/.chezmoiscripts/00-test.sh"
capture verify_pure_dotfiles_dir "$SANDBOX/bad-scripts"
assert_status "guard fails explicitly when .chezmoiscripts is added to dotfiles/" 1
assert_stderr_has "guard names forbidden .chezmoiscripts directory" ".chezmoiscripts"

# 3. Zero leftover HAKU_PACKS_EXCLUDE_SCRIPTS / packs_reset_onchange_state workarounds
exclude_refs="$(grep -rnE 'HAKU_PACKS_EXCLUDE_SCRIPTS|packs_reset_onchange_state|reset-scripts' \
  "$HAKU_ROOT/runtime" "$HAKU_ROOT/make" "$HAKU_ROOT/scripts" "$HAKU_ROOT/dotfiles" "$HAKU_ROOT/session-sync" || true)"
assert_eq "0 active references to HAKU_PACKS_EXCLUDE_SCRIPTS or reset-scripts" "" "$exclude_refs"

# 4. Plane 1 direct stage orchestrator resolves every stage file and supports DRY_RUN
stage_runner="$HAKU_ROOT/runtime/scripts/install-stages.sh"
assert_eq "install-stages.sh exists and is executable" "1" "$(test -x "$stage_runner" && echo 1 || echo 0)"

capture with_runtime << 'EOF'
# shellcheck disable=SC1091
source "$HAKU_ROOT/runtime/scripts/install-stages.sh"
DRY_RUN=true HAKU_ROLE=padre install_system_stages
EOF
assert_status "install_system_stages dry-run succeeds" 0
assert_has "install_system_stages dry-run previews Plane 1 stages" "$captured_stdout" "Plane 1 stages (padre):"
