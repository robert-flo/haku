#!/usr/bin/env bash
# Stage 2 PADRE (c): system git safe.directory entries and declarative
# $ZROOT symlinks. Uses real git against GIT_CONFIG_SYSTEM inside SANDBOX.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

captured_stdout=""
# shellcheck disable=SC2034 # read by assert_stderr_has
captured_stderr=""
# shellcheck disable=SC2034 # read by assert_status
captured_status=0

zroot="$SANDBOX/z"
workspace_dir="$zroot/pj-omarchy"
git_sys="$SANDBOX/gitconfig.system"
mkdir -p -- "$workspace_dir/fo-omarchy" "$workspace_dir/rf-fork-docs"

run_links() {
  local role="$1"
  local dry_run="${2:-false}"

  # shellcheck disable=SC2016 # expanded by the inner bash -c process
  env \
    ZROOT="$zroot" \
    OMARCHY_WORKSPACE_DIR="$workspace_dir" \
    GIT_CONFIG_SYSTEM="$git_sys" \
    bash -c '
      set -Eeuo pipefail
      HAKU_ROOT="$1"
      role="$2"
      dry_run="$3"
      source "$HAKU_ROOT/runtime/lib/load.sh"
      source "$HAKU_ROOT/runtime/scripts/workspace-links.sh"
      ROLE="$role"
      DRY_RUN="$dry_run"
      workspace_links_main
      printf "CHANGES=%d\n" "$CHANGES"
    ' _ "$HAKU_ROOT" "$role" "$dry_run"
}

# Seed duplicate safe.directory entries.
git config --file "$git_sys" --add safe.directory /dup/path
git config --file "$git_sys" --add safe.directory /dup/path

# 1. Dry-run: dedup (1) + 2 safe.directory (2) + 2 symlinks (2) = CHANGES=5, no mutations.
capture run_links padre true
assert_status "dry-run exits 0" 0
assert_has "dry-run counts CHANGES=5" "$captured_stdout" "CHANGES=5"
assert_eq "dry-run leaves duplicates untouched" "2" "$(git config --file "$git_sys" --get-all safe.directory | wc -l)"
if [[ -e "$zroot/fo-omarchy" || -L "$zroot/fo-omarchy" ]]; then
  fail "dry-run must not create symlinks"
fi
pass "dry-run left symlinks untouched"

# 2. Test de segunda corrida: run 1 converges all 5; run 2 gives CHANGES=0.
capture run_links padre false
assert_status "run 1 exits 0" 0
assert_has "run 1 reports CHANGES=5" "$captured_stdout" "CHANGES=5"
assert_eq "safe.directory deduplicated and completed" "3" "$(git config --file "$git_sys" --get-all safe.directory | wc -l)"
assert_eq "fo-omarchy symlink target" "$workspace_dir/fo-omarchy" "$(readlink "$zroot/fo-omarchy")"
assert_eq "fork-docs symlink target" "$workspace_dir/rf-fork-docs" "$(readlink "$zroot/fork-docs")"

capture run_links padre false
assert_status "run 2 exits 0" 0
assert_has "run 2 reports CHANGES=0" "$captured_stdout" "CHANGES=0"

# 3. Never overwrite a real directory with a symlink.
rm -f -- "$zroot/fork-docs"
mkdir -p -- "$zroot/fork-docs"
capture run_links padre false
assert_status "real directory at symlink path aborts" 1
assert_stderr_has "error mentions directorio real" "directorio real"
rmdir -- "$zroot/fork-docs"

# 4. Missing target aborts outside dry-run.
rmdir -- "$workspace_dir/rf-fork-docs"
capture run_links padre false
assert_status "missing symlink target aborts" 1
assert_stderr_has "error mentions missing target" "no existe"

# 5. ROLE=hija is a no-op with CHANGES=0.
capture run_links hija false
assert_status "hija run exits 0" 0
assert_has "hija run keeps CHANGES=0" "$captured_stdout" "CHANGES=0"
