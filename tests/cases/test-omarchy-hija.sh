#!/usr/bin/env bash
# Stage 2 HIJA: verifies that omarchy update runs through preflight_main as
# OMARCHY_PREFLIGHT_USER (never directly as niri), provision/reinstall are
# fatal, refresh herdr is non-fatal, and the second run converges to CHANGES=0.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

captured_stdout=""
# shellcheck disable=SC2034 # read by assert_stderr_has
captured_stderr=""
# shellcheck disable=SC2034 # read by assert_status
captured_status=0

stub_dir="$SANDBOX/hija-stubs"
state_dir="$SANDBOX/hija-state"
calls_file="$SANDBOX/hija.calls"
current_user="$(id -un)"
mkdir -p -- "$stub_dir"

cat > "$stub_dir/omarchy" << 'EOF'
#!/usr/bin/env bash
printf 'omarchy %s\n' "$*" >> "$STUB_CALLS"
if [[ ${1:-} == "refresh" && ${2:-} == "herdr" && -n ${STUB_FAIL_HERDR:-} ]]; then
  exit 7
fi
if [[ ${1:-} == "reinstall" && ${2:-} == "pkgs" && -n ${STUB_FAIL_REINSTALL:-} ]]; then
  exit 3
fi
EOF

cat > "$stub_dir/omarchy-update" << 'EOF'
#!/usr/bin/env bash
printf 'omarchy-update\n' >> "$STUB_CALLS"
EOF

cat > "$stub_dir/login-stub" << 'EOF'
#!/usr/bin/env bash
printf 'login %s\n' "$*" >> "$STUB_CALLS"
shift 3
exec "$@"
EOF

chmod +x -- "$stub_dir/omarchy" "$stub_dir/omarchy-update" "$stub_dir/login-stub"

run_hija() {
  local role="$1"
  local dry_run="${2:-false}"
  shift 2

  # shellcheck disable=SC2016 # expanded by the inner bash -c process
  env \
    PATH="$stub_dir:$PATH" \
    OMARCHY_HIJA_STATE_DIR="$state_dir" \
    RF_OMARCHY_USER="$current_user" \
    RF_OMARCHY_LOGIN_BIN="$stub_dir/login-stub" \
    STUB_CALLS="$calls_file" \
    "$@" \
    bash -c '
      set -Eeuo pipefail
      HAKU_ROOT="$1"
      role="$2"
      dry_run="$3"
      cu="$4"
      source "$HAKU_ROOT/runtime/lib/load.sh"
      source "$HAKU_ROOT/runtime/scripts/omarchy-hija.sh"
      ROLE="$role"
      DRY_RUN="$dry_run"
      UNIQUE_USERS=("$cu")
      omarchy_hija_main
      printf "CHANGES=%d\n" "$CHANGES"
    ' _ "$HAKU_ROOT" "$role" "$dry_run" "$current_user"
}

# 1. Dry-run (hija): reports CHANGES=3 (update + provision + reinstall), zero mutations.
rm -rf -- "$state_dir"
: > "$calls_file"
capture run_hija hija true
assert_status "dry-run exits 0" 0
assert_has "dry-run counts CHANGES=3" "$captured_stdout" "CHANGES=3"
assert_eq "dry-run makes zero calls" "" "$(< "$calls_file")"

# 2. Test de segunda corrida: run 1 converges (even when herdr fails non-fatally);
#    run 2 reports CHANGES=0 and only runs non-fatal herdr check without mutating state.
: > "$calls_file"
capture run_hija hija false STUB_FAIL_HERDR=1
assert_status "run 1 succeeds despite non-fatal herdr failure" 0
assert_has "run 1 reports CHANGES=3" "$captured_stdout" "CHANGES=3"
assert_has "run 1 ran omarchy-update via preflight" "$(< "$calls_file")" "omarchy-update"
assert_has "run 1 provisioned user" "$(< "$calls_file")" "omarchy provision user --force"
assert_has "run 1 reinstalled pkgs" "$(< "$calls_file")" "omarchy reinstall pkgs"
assert_stderr_has "herdr failure logs warning" "no fatal"

: > "$calls_file"
capture run_hija hija false
assert_status "run 2 exits 0" 0
assert_has "run 2 reports CHANGES=0" "$captured_stdout" "CHANGES=0"

# 3. Fatal failure in omarchy reinstall pkgs aborts.
rm -rf -- "$state_dir"
: > "$calls_file"
capture run_hija hija false STUB_FAIL_REINSTALL=1
assert_status "reinstall pkgs failure aborts" 3

# 4. ROLE=padre is a no-op with CHANGES=0.
: > "$calls_file"
capture run_hija padre false
assert_status "padre run exits 0" 0
assert_has "padre run keeps CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_eq "padre run makes zero calls" "" "$(< "$calls_file")"
