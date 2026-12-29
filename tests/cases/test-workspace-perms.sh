#!/usr/bin/env bash
# Stage 2 PADRE (b): drift-gated workspace permissions/ACLs and per-repo git
# config convergence. Uses stubbed stat/getfacl/chown/chmod/setfacl/find inside
# SANDBOX so the case never relies on root or wheel membership.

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

stub_dir="$SANDBOX/wp-stubs"
workspace_dir="$SANDBOX/pj-omarchy"
state_file="$SANDBOX/wp.state"
mut_calls="$SANDBOX/wp.calls"
mkdir -p -- "$stub_dir" "$workspace_dir"

# Create two real git repositories (one fork with upstream, one plain repo).
git init -q -- "$workspace_dir/plain-repo"
git init -q -- "$workspace_dir/fork-repo"
git -C "$workspace_dir/plain-repo" config core.fileMode true
git -C "$workspace_dir/fork-repo" config core.fileMode true
git -C "$workspace_dir/fork-repo" config remote.upstream.url https://github.com/upstream/fork-repo.git
git -C "$workspace_dir/fork-repo" config remote.upstream.gh-resolved base

# Make workspace root setgid so [[ -g $WORKSPACE_DIR ]] reflects converged state.
chmod 2770 -- "$workspace_dir"

cat > "$stub_dir/stat" << 'EOF'
#!/usr/bin/env bash
if [[ ${1:-} == "-c" && ${2:-} == "%G" ]]; then
  if [[ -f $STUB_STATE_FILE ]] && grep -qx 'perms:ok' "$STUB_STATE_FILE"; then
    printf 'wheel\n'
  else
    printf 'niri\n'
  fi
  exit 0
fi
exec /usr/bin/stat "$@"
EOF

cat > "$stub_dir/getfacl" << 'EOF'
#!/usr/bin/env bash
if [[ -f $STUB_STATE_FILE ]] && grep -qx 'perms:ok' "$STUB_STATE_FILE"; then
  printf 'default:group:wheel:rwx\n'
else
  printf 'user::rwx\n'
fi
EOF

cat > "$stub_dir/find" << 'EOF'
#!/usr/bin/env bash
if [[ $* == *"-not -group"* || $* == *"-not -perm -2000"* ]]; then
  exit 0
fi
exec /usr/bin/find "$@"
EOF

for tool in chown chmod setfacl; do
  cat > "$stub_dir/$tool" << EOF
#!/usr/bin/env bash
printf '$tool %s\n' "\$*" >> "\$STUB_MUT_CALLS"
if [[ $tool == "setfacl" && \$* == *"-d -m"* ]]; then
  printf 'perms:ok\n' >> "\$STUB_STATE_FILE"
fi
EOF
  chmod +x -- "$stub_dir/$tool"
done
chmod +x -- "$stub_dir/stat" "$stub_dir/getfacl" "$stub_dir/find"

run_wp() {
  local role="$1"
  local dry_run="${2:-false}"

  # shellcheck disable=SC2016 # expanded by the inner bash -c process
  env \
    PATH="$stub_dir:$PATH" \
    OMARCHY_WORKSPACE_DIR="$workspace_dir" \
    STUB_STATE_FILE="$state_file" \
    STUB_MUT_CALLS="$mut_calls" \
    bash -c '
      set -Eeuo pipefail
      HAKU_ROOT="$1"
      role="$2"
      dry_run="$3"
      source "$HAKU_ROOT/runtime/lib/load.sh"
      source "$HAKU_ROOT/runtime/scripts/workspace-perms.sh"
      ROLE="$role"
      DRY_RUN="$dry_run"
      workspace_perms_main
      printf "CHANGES=%d\n" "$CHANGES"
    ' _ "$HAKU_ROOT" "$role" "$dry_run"
}

# 1. Dry-run when perms drift + 2 core.fileMode + 1 gh-resolved = CHANGES=4, zero mutations.
: > "$state_file"
: > "$mut_calls"
capture run_wp padre true
assert_status "dry-run exits 0" 0
assert_has "dry-run counts perms + 2 fileMode + 1 gh-resolved (CHANGES=4)" "$captured_stdout" "CHANGES=4"
assert_eq "dry-run performs zero chown/chmod/setfacl calls" "0" "$(line_count "$mut_calls")"
assert_eq "dry-run leaves plain-repo core.fileMode untouched" "true" "$(git -C "$workspace_dir/plain-repo" config --get core.fileMode)"

# 2. Test de segunda corrida: run 1 converges all 4; run 2 gives CHANGES=0 and zero mutations.
: > "$state_file"
: > "$mut_calls"
capture run_wp padre false
assert_status "run 1 exits 0" 0
assert_has "run 1 reports CHANGES=4" "$captured_stdout" "CHANGES=4"
assert_eq "plain-repo core.fileMode is now false" "false" "$(git -C "$workspace_dir/plain-repo" config --get core.fileMode)"
assert_eq "fork-repo core.fileMode is now false" "false" "$(git -C "$workspace_dir/fork-repo" config --get core.fileMode)"
assert_eq "fork-repo origin gh-resolved is base" "base" "$(git -C "$workspace_dir/fork-repo" config --get remote.origin.gh-resolved)"
if git -C "$workspace_dir/fork-repo" config --get remote.upstream.gh-resolved > /dev/null 2>&1; then
  fail "fork-repo remote.upstream.gh-resolved should have been unset"
fi
pass "fork-repo remote.upstream.gh-resolved unset"
if git -C "$workspace_dir/plain-repo" config --get remote.origin.gh-resolved > /dev/null 2>&1; then
  fail "plain-repo without upstream must not get remote.origin.gh-resolved"
fi
pass "plain-repo without upstream left without gh-resolved"

: > "$mut_calls"
capture run_wp padre false
assert_status "run 2 exits 0" 0
assert_has "run 2 reports CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_eq "run 2 performs zero chown/chmod/setfacl calls" "0" "$(line_count "$mut_calls")"

# 3. ROLE=hija is a no-op with CHANGES=0.
: > "$mut_calls"
capture run_wp hija false
assert_status "hija run exits 0" 0
assert_has "hija run keeps CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_eq "hija run performs zero mutations" "0" "$(line_count "$mut_calls")"

# 4. Empty ROLE aborts fail-fast.
capture run_wp "" false
assert_status "empty ROLE aborts" 1
assert_stderr_has "empty ROLE error explains expected values" "padre o hija"
