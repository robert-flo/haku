#!/usr/bin/env bash
# Stage 2 PADRE (a): meta-workspace deployment, child repo alignment, and
# non-fatal .code-workspace check. Uses a stubbed git binary inside SANDBOX.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

captured_stdout=""
# shellcheck disable=SC2034 # read by assert_stderr_has
captured_stderr=""
# shellcheck disable=SC2034 # read by assert_status
captured_status=0

line_count() {
  local file="$1"
  local count=""

  if [[ ! -f $file ]]; then
    printf '0\n'
    return 0
  fi
  count="$(wc -l < "$file")"
  printf '%s\n' "$((count))"
}

stub_dir="$SANDBOX/workspace-stubs"
zroot="$SANDBOX/z"
workspace_dir="$zroot/pj-omarchy"
git_calls="$SANDBOX/git.calls"
pj_calls="$SANDBOX/pj.calls"
mkdir -p -- "$stub_dir"

cat > "$stub_dir/git" << 'EOF'
#!/usr/bin/env bash
printf '%s|%s\n' "${RAVN_WT_NO_RENAME_MIGRATE:-}" "$*" >> "$STUB_GIT_CALLS"
if [[ ${1:-} == "clone" ]]; then
  target="${*: -1}"
  mkdir -p -- "$target/.git"
  if [[ -n ${STUB_CREATE_PJ:-} ]]; then
    cat > "$target/pj" << 'PJ'
#!/usr/bin/env bash
printf '%s|%s\n' "${RAVN_WT_NO_RENAME_MIGRATE:-}" "$*" >> "$STUB_PJ_CALLS"
PJ
    chmod +x -- "$target/pj"
  fi
fi
EOF
chmod +x -- "$stub_dir/git"

run_workspace() {
  local role="$1"
  local dry_run="${2:-false}"

  # shellcheck disable=SC2016 # expanded by the inner bash -c process
  env \
    PATH="$stub_dir:$PATH" \
    ZROOT="$zroot" \
    OMARCHY_WORKSPACE_DIR="$workspace_dir" \
    STUB_GIT_CALLS="$git_calls" \
    STUB_PJ_CALLS="$pj_calls" \
    bash -c '
      set -Eeuo pipefail
      HAKU_ROOT="$1"
      role="$2"
      dry_run="$3"
      source "$HAKU_ROOT/runtime/lib/load.sh"
      source "$HAKU_ROOT/runtime/scripts/workspace.sh"
      ROLE="$role"
      DRY_RUN="$dry_run"
      workspace_main
      printf "CHANGES=%d\n" "$CHANGES"
      printf "RAVN_WT_NO_RENAME_MIGRATE=%s\n" "${RAVN_WT_NO_RENAME_MIGRATE:-}"
    ' _ "$HAKU_ROOT" "$role" "$dry_run"
}

# 1. Dry-run (padre) when meta-workspace does not exist: CHANGES=2, zero git calls.
: > "$git_calls"
capture run_workspace padre true
assert_status "dry-run exits 0" 0
assert_has "dry-run counts clone + pj listo (CHANGES=2)" "$captured_stdout" "CHANGES=2"
assert_has "dry-run exports RAVN_WT_NO_RENAME_MIGRATE=1" "$captured_stdout" "RAVN_WT_NO_RENAME_MIGRATE=1"
assert_eq "dry-run makes zero git calls" "0" "$(line_count "$git_calls")"
if [[ -d $workspace_dir ]]; then
  fail "dry-run must not create $workspace_dir"
fi
pass "dry-run left $workspace_dir untouched"

# 2. Existing workspace with proyecto.yml manifest: run 1 clones missing child repo;
#    run 2 (Test de segunda corrida) reports CHANGES=0 and zero git calls.
mkdir -p -- "$workspace_dir/.git" "$workspace_dir/repo-ok/.git"
touch -- "$workspace_dir/pj-omarchy.code-workspace"
cat > "$workspace_dir/proyecto.yml" << 'EOF'
proyecto: pj-omarchy
repos:
  - dir: repo-ok
    repo: rf-2027/repo-ok
    rama: main
  - dir: repo-missing
    repo: rf-2027/repo-missing
    rama: dev
EOF

: > "$git_calls"
capture run_workspace padre false
assert_status "run 1 exits 0" 0
assert_has "run 1 counts missing child repo (CHANGES=1)" "$captured_stdout" "CHANGES=1"
assert_eq "run 1 calls git once" "1" "$(line_count "$git_calls")"
assert_has "run 1 clones missing child with branch dev and rename-migrate off" "$(< "$git_calls")" "1|clone -b dev https://github.com/rf-2027/repo-missing.git $workspace_dir/repo-missing"

: > "$git_calls"
capture run_workspace padre false
assert_status "run 2 exits 0" 0
assert_has "run 2 reports CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_eq "run 2 makes zero git calls (no pull, no clone)" "0" "$(line_count "$git_calls")"

# 3. Fresh clone with executable ./pj: clones meta repo and runs ./pj listo.
rm -rf -- "$workspace_dir"
: > "$git_calls"
: > "$pj_calls"
STUB_CREATE_PJ=1 capture run_workspace padre false
assert_status "fresh clone run exits 0" 0
assert_has "fresh clone counts meta clone + pj listo (CHANGES=2)" "$captured_stdout" "CHANGES=2"
assert_eq "fresh clone calls git clone once" "1" "$(line_count "$git_calls")"
assert_eq "fresh clone runs ./pj listo once" "1" "$(line_count "$pj_calls")"
assert_has "fresh clone passes RAVN_WT_NO_RENAME_MIGRATE=1 to ./pj listo" "$(< "$pj_calls")" "1|listo"

# 4. ROLE=hija is a no-op with CHANGES=0.
: > "$git_calls"
capture run_workspace hija false
assert_status "hija run exits 0" 0
assert_has "hija run keeps CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_eq "hija run makes zero git calls" "0" "$(line_count "$git_calls")"

# 5. Invalid/empty ROLE aborts fail-fast.
capture run_workspace "" false
assert_status "empty ROLE aborts" 1
assert_stderr_has "empty ROLE error explains expected values" "padre o hija"
