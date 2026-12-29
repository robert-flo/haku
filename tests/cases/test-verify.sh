#!/usr/bin/env bash
# Stage 3: read-only final verification, summary, and optional --full
# delegation. Stubs stand in for pacman, omarchy, and workstation-converge.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

captured_stdout=""
# shellcheck disable=SC2034 # read by assert_stderr_has
captured_stderr=""
# shellcheck disable=SC2034 # read by assert_status
captured_status=0

stub_dir="$SANDBOX/verify-stubs"
calls_file="$SANDBOX/verify.calls"
converge_calls="$SANDBOX/converge.calls"
current_user="$(id -un)"
mkdir -p -- "$stub_dir"

cat > "$stub_dir/pacman" << 'EOF'
#!/usr/bin/env bash
printf 'pacman %s\n' "$*" >> "$STUB_CALLS"
if [[ ${1:-} == "-Q" ]]; then
  if [[ -n ${STUB_FAIL_PKGS:-} ]]; then
    exit 1
  fi
  if [[ -n ${STUB_DEV_PKGS_ONLY:-} && $2 == "omarchy" ]]; then
    exit 1
  fi
  exit 0
fi
if [[ ${1:-} == "-Sl" ]]; then
  if [[ -n ${STUB_FAIL_REPO:-} ]]; then
    exit 1
  fi
  exit 0
fi
exit 1
EOF

cat > "$stub_dir/omarchy" << 'EOF'
#!/usr/bin/env bash
printf 'omarchy %s\n' "$*" >> "$STUB_CALLS"
if [[ -n ${STUB_FAIL_DEV_STATUS:-} ]]; then
  exit 1
fi
EOF

cat > "$stub_dir/converge-stub" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_CONVERGE_CALLS"
EOF

chmod +x -- "$stub_dir/pacman" "$stub_dir/omarchy" "$stub_dir/converge-stub"

run_verify() {
  local role="$1"
  local dry_run="${2:-false}"
  local full="${3:-false}"
  local only_user="${4:-}"
  shift 4

  # shellcheck disable=SC2016 # expanded by the inner bash -c process
  env \
    PATH="$stub_dir:$PATH" \
    RF_OMARCHY_USER="$current_user" \
    WORKSTATION_CONVERGE_BIN="$stub_dir/converge-stub" \
    STUB_CALLS="$calls_file" \
    STUB_CONVERGE_CALLS="$converge_calls" \
    "$@" \
    bash -c '
      set -Eeuo pipefail
      HAKU_ROOT="$1"
      role="$2"
      dry_run="$3"
      full="$4"
      only_user="$5"
      source "$HAKU_ROOT/runtime/lib/load.sh"
      source "$HAKU_ROOT/runtime/scripts/verify.sh"
      ROLE="$role"
      DRY_RUN="$dry_run"
      FULL_CONVERGENCE="$full"
      ONLY_USER="$only_user"
      verify_main
      printf "CHANGES=%d\n" "$CHANGES"
    ' _ "$HAKU_ROOT" "$role" "$dry_run" "$full" "$only_user"
}

# 1. Dry-run skips package/repo/dev-status audits and prints summary.
: > "$calls_file"
capture run_verify padre true false ""
assert_status "dry-run exits 0" 0
assert_has "dry-run prints informational message" "$captured_stdout" "[DRY-RUN]"
assert_has "dry-run prints planned count" "$captured_stdout" "Cambios previstos: 0"
assert_eq "dry-run performs zero audits" "" "$(< "$calls_file")"

# 2. Test de segunda corrida (padre with dev packages): run 1 and run 2 both report CHANGES=0.
: > "$calls_file"
capture run_verify padre false false "" STUB_DEV_PKGS_ONLY=1
assert_status "padre run 1 with dev packages exits 0" 0
assert_has "padre run 1 reports CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_has "padre run 1 ran omarchy dev status" "$(< "$calls_file")" "omarchy dev status"

: > "$calls_file"
capture run_verify padre false false "" STUB_DEV_PKGS_ONLY=1
assert_status "padre run 2 exits 0" 0
assert_has "padre run 2 reports CHANGES=0" "$captured_stdout" "CHANGES=0"

# 3. hija fails if only dev packages are installed.
capture run_verify hija false false "" STUB_DEV_PKGS_ONLY=1
assert_status "hija rejects dev-only packages" 1

# 4. Missing repo aborts verification.
capture run_verify padre false false "" STUB_FAIL_REPO=1
assert_status "missing pacman repo aborts" 1

# 5. --full delegates with --dry-run and --only-user.
: > "$converge_calls"
capture run_verify padre true true niri
assert_status "--full dry-run exits 0" 0
assert_eq "--full passes expected flags" "--only-user niri --dry-run" "$(< "$converge_calls")"
