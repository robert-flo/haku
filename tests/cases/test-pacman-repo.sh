#!/usr/bin/env bash
# Stages 1.4 and 1.5: omarchy-personal pacman drop-in and role-dependent dev
# flag. Runs exclusively against a sandbox PACMAN_D directory.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

captured_stdout=""
# shellcheck disable=SC2034 # read by assert_stderr_has
captured_stderr=""
# shellcheck disable=SC2034 # read by assert_status
captured_status=0

pacman_d="$SANDBOX/pacman.d"
dropin="$pacman_d/omarchy-personal.conf"
dev_flag="$pacman_d/omarchy-personal-dev.flag"

run_pacman_repo() {
  local role="$1"
  local dry_run="${2:-false}"

  # shellcheck disable=SC2016 # expanded by the inner bash -c process
  env \
    PACMAN_D="$pacman_d" \
    bash -c '
      set -Eeuo pipefail
      HAKU_ROOT="$1"
      role="$2"
      dry_run="$3"
      source "$HAKU_ROOT/runtime/lib/load.sh"
      source "$HAKU_ROOT/runtime/scripts/pacman-repo.sh"
      ROLE="$role"
      DRY_RUN="$dry_run"
      pacman_repo_main
      printf "CHANGES=%d\n" "$CHANGES"
      printf "PACMAN_CONFIG_CHANGED=%s\n" "$PACMAN_CONFIG_CHANGED"
    ' _ "$HAKU_ROOT" "$role" "$dry_run"
}

# 1. Dry-run when drop-in and flag are missing (padre): CHANGES=2, no files created.
capture run_pacman_repo padre true
assert_status "dry-run exits 0" 0
assert_has "dry-run counts two changes" "$captured_stdout" "CHANGES=2"
assert_has "dry-run marks PACMAN_CONFIG_CHANGED=true" "$captured_stdout" "PACMAN_CONFIG_CHANGED=true"
if [[ -e $dropin || -e $dev_flag ]]; then
  fail "dry-run must not create drop-in or dev flag"
fi
pass "dry-run left $pacman_d untouched"

# 2. Test de segunda corrida (padre): run 1 creates drop-in + flag; run 2 has CHANGES=0.
capture run_pacman_repo padre false
assert_status "padre run 1 exits 0" 0
assert_has "padre run 1 counts CHANGES=2" "$captured_stdout" "CHANGES=2"
assert_has "padre run 1 marks PACMAN_CONFIG_CHANGED=true" "$captured_stdout" "PACMAN_CONFIG_CHANGED=true"
assert_exists "drop-in created" "$dropin"
assert_exists "dev flag created for padre" "$dev_flag"
assert_eq "drop-in mode is 644" "644" "$(stat -c '%a' "$dropin")"
# shellcheck disable=SC2016 # literal $arch expected in pacman drop-in
assert_has "drop-in preserves literal \$arch" "$(< "$dropin")" 'stable/$arch'

dropin_mtime="$(stat -c '%Y' "$dropin")"
flag_mtime="$(stat -c '%Y' "$dev_flag")"

capture run_pacman_repo padre false
assert_status "padre run 2 exits 0" 0
assert_has "padre run 2 reports CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_has "padre run 2 keeps PACMAN_CONFIG_CHANGED=false" "$captured_stdout" "PACMAN_CONFIG_CHANGED=false"
assert_eq "padre run 2 leaves drop-in mtime untouched" "$dropin_mtime" "$(stat -c '%Y' "$dropin")"
assert_eq "padre run 2 leaves dev flag mtime untouched" "$flag_mtime" "$(stat -c '%Y' "$dev_flag")"

# 3. Switching to hija removes dev flag (CHANGES=1); second hija run is CHANGES=0.
capture run_pacman_repo hija false
assert_status "hija run 1 exits 0" 0
assert_has "hija run 1 counts CHANGES=1" "$captured_stdout" "CHANGES=1"
assert_has "hija run 1 marks PACMAN_CONFIG_CHANGED=true" "$captured_stdout" "PACMAN_CONFIG_CHANGED=true"
assert_exists "drop-in stays for hija" "$dropin"
if [[ -e $dev_flag ]]; then
  fail "hija run 1 must remove dev flag"
fi
pass "hija run 1 removed dev flag"

capture run_pacman_repo hija false
assert_status "hija run 2 exits 0" 0
assert_has "hija run 2 reports CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_has "hija run 2 keeps PACMAN_CONFIG_CHANGED=false" "$captured_stdout" "PACMAN_CONFIG_CHANGED=false"

# 4. Invalid or empty ROLE aborts fail-fast.
capture run_pacman_repo "" false
assert_status "empty ROLE aborts" 1
assert_stderr_has "empty ROLE error explains expected values" "padre o hija"
