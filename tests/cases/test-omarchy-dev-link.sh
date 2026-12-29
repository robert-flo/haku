#!/usr/bin/env bash
# Stage 2 PADRE (d): Live Mode via `omarchy dev link` run strictly as
# OMARCHY_PREFLIGHT_USER. Verifies symlink realpath resolution, dry-run safety,
# and second-run idempotency (CHANGES=0).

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

stub_dir="$SANDBOX/dev-link-stubs"
real_dev_dir="$SANDBOX/pj-omarchy/fo-omarchy"
sym_dev_dir="$SANDBOX/z/fo-omarchy"
omarchy_conf="$SANDBOX/omarchy.conf"
calls_file="$SANDBOX/dev-link.calls"
current_user="$(id -un)"
mkdir -p -- "$stub_dir" "$real_dev_dir" "$SANDBOX/z"
ln -sfn "$real_dev_dir" "$sym_dev_dir"

cat > "$stub_dir/omarchy" << 'EOF'
#!/usr/bin/env bash
printf 'omarchy %s\n' "$*" >> "$STUB_CALLS"
if [[ ${1:-} == "dev" && ${2:-} == "link" ]]; then
  printf 'export OMARCHY_PATH="%s"\n' "$3" > "$STUB_OMARCHY_CONF"
fi
EOF

cat > "$stub_dir/login-stub" << 'EOF'
#!/usr/bin/env bash
printf 'login %s\n' "$*" >> "$STUB_CALLS"
# Execute trailing omarchy command to simulate state update.
shift 3
exec "$@"
EOF

chmod +x -- "$stub_dir/omarchy" "$stub_dir/login-stub"

run_dev_link() {
  local role="$1"
  local dry_run="${2:-false}"
  local omarchy_user="${3:-$current_user}"

  # shellcheck disable=SC2016 # expanded by the inner bash -c process
  env \
    PATH="$stub_dir:$PATH" \
    DEV_DIR="$sym_dev_dir" \
    OMARCHY_CONF="$omarchy_conf" \
    RF_OMARCHY_USER="$omarchy_user" \
    RF_OMARCHY_LOGIN_BIN="$stub_dir/login-stub" \
    STUB_CALLS="$calls_file" \
    STUB_OMARCHY_CONF="$omarchy_conf" \
    bash -c '
      set -Eeuo pipefail
      HAKU_ROOT="$1"
      role="$2"
      dry_run="$3"
      source "$HAKU_ROOT/runtime/lib/load.sh"
      source "$HAKU_ROOT/runtime/scripts/omarchy-dev-link.sh"
      ROLE="$role"
      DRY_RUN="$dry_run"
      omarchy_dev_link_main
      printf "CHANGES=%d\n" "$CHANGES"
    ' _ "$HAKU_ROOT" "$role" "$dry_run"
}

real_path="$(realpath -e "$sym_dev_dir")"

# 1. Dry-run when /etc/omarchy.conf is missing: CHANGES=1, zero mutations.
rm -f -- "$omarchy_conf"
: > "$calls_file"
capture run_dev_link padre true
assert_status "dry-run exits 0" 0
assert_has "dry-run reports CHANGES=1" "$captured_stdout" "CHANGES=1"
assert_eq "dry-run makes zero calls" "0" "$(line_count "$calls_file")"
assert_has "dry-run prints resolved realpath" "$captured_stdout" "$real_path"

# 2. Test de segunda corrida: run 1 links realpath; run 2 sees realpath and reports CHANGES=0.
: > "$calls_file"
capture run_dev_link padre false
assert_status "run 1 exits 0" 0
assert_has "run 1 reports CHANGES=1" "$captured_stdout" "CHANGES=1"
assert_has "omarchy.conf holds resolved realpath" "$(< "$omarchy_conf")" "export OMARCHY_PATH=\"$real_path\""

: > "$calls_file"
capture run_dev_link padre false
assert_status "run 2 exits 0" 0
assert_has "run 2 reports CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_eq "run 2 makes zero omarchy dev link calls" "0" "$(line_count "$calls_file")"

# 3. Stale symlink target triggers re-link via configured OMARCHY_PREFLIGHT_USER.
printf 'export OMARCHY_PATH="/stale/path"\n' > "$omarchy_conf"
: > "$calls_file"
capture run_dev_link padre false "$current_user"
assert_status "stale path re-link exits 0" 0
assert_has "stale path increments CHANGES=1" "$captured_stdout" "CHANGES=1"
assert_has "omarchy.conf updated to realpath" "$(< "$omarchy_conf")" "export OMARCHY_PATH=\"$real_path\""

# 4. ROLE=hija is a no-op with CHANGES=0.
: > "$calls_file"
capture run_dev_link hija false
assert_status "hija run exits 0" 0
assert_has "hija run keeps CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_eq "hija run makes zero calls" "0" "$(line_count "$calls_file")"
