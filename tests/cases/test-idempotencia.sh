#!/usr/bin/env bash
# Migrated from workstation/scripts/omarchy-onboarding/ci-idempotencia.sh:
# verifies that `bin/haku --dry-run` for both PADRE and HIJA is:
#   1. Deterministic across two consecutive runs (after stripping ANSI and mktemp paths).
#   2. Completely harmless: sandbox, /etc/pacman.conf, and git config --system are unchanged.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

haku="$HAKU_ROOT/bin/haku"
idem_root="$SANDBOX/idempotencia"
idem_data_dir=""
mkdir -p -- "$idem_root/z"

admin_group="$(id -gn)"
sandbox_data idem-workstation workstation.yaml > "$SANDBOX/idem-workstation.dir" << EOF
workstation:
  role: padre
  bin: /usr/bin/workstation-converge
  admin_group: ${admin_group}
  users: []
  disposable_users: []
  hardware: false
  amnesic: false
  sddm: false
  sudoers_dir: /etc/sudoers.d
EOF
idem_data_dir="$(< "$SANDBOX/idem-workstation.dir")"

normalize_output() {
  sed -E \
    -e 's/\x1b\[[0-9;]*[a-zA-Z]//g' \
    -e 's/\\e\[[0-9;]*[a-zA-Z]//g' \
    -e 's/\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\]/[TS]/g' \
    -e 's#/tmp/[^ ]*#/tmp/X#g'
}

snapshot_system() {
  local prefix="$1"
  find "$idem_root" -printf '%p %m %u %g\n' | sort > "${prefix}.sandbox"
  if [[ -r /etc/pacman.conf ]]; then
    cat /etc/pacman.conf > "${prefix}.pacman"
  else
    : > "${prefix}.pacman"
  fi
  (git -C / config --system --list 2> /dev/null || true) | sort > "${prefix}.git"
}

run_role_dry() {
  local role_flag="$1"
  local out_file="$2"
  env \
    HAKU_DATA_DIR="$idem_data_dir" \
    ZROOT="$idem_root/z" \
    OMARCHY_WORKSPACE_DIR="$idem_root/z/pj-omarchy" \
    "$haku" --dry-run --skip-fork-sync "$role_flag" < /dev/null 2>&1 | normalize_output > "$out_file"
}

snapshot_system "$SANDBOX/before"

# 1. PADRE idempotency
run_role_dry --padre "$SANDBOX/padre-run1.txt"
run_role_dry --padre "$SANDBOX/padre-run2.txt"
if ! diff -u "$SANDBOX/padre-run1.txt" "$SANDBOX/padre-run2.txt" > /dev/null; then
  fail "PADRE --dry-run output differs between consecutive runs"
fi
pass "PADRE --dry-run is deterministic across two runs"

# 2. HIJA idempotency
run_role_dry --hija "$SANDBOX/hija-run1.txt"
run_role_dry --hija "$SANDBOX/hija-run2.txt"
if ! diff -u "$SANDBOX/hija-run1.txt" "$SANDBOX/hija-run2.txt" > /dev/null; then
  fail "HIJA --dry-run output differs between consecutive runs"
fi
pass "HIJA --dry-run is deterministic across two runs"

# 3. Harmlessness snapshots
snapshot_system "$SANDBOX/after"
if ! diff -u "$SANDBOX/before.sandbox" "$SANDBOX/after.sandbox" > /dev/null; then
  fail "sandbox was mutated by --dry-run"
fi
pass "sandbox unchanged after PADRE and HIJA --dry-run"

if ! diff -u "$SANDBOX/before.pacman" "$SANDBOX/after.pacman" > /dev/null; then
  fail "/etc/pacman.conf was mutated by --dry-run"
fi
pass "/etc/pacman.conf unchanged after PADRE and HIJA --dry-run"

if ! diff -u "$SANDBOX/before.git" "$SANDBOX/after.git" > /dev/null; then
  fail "git config --system was mutated by --dry-run"
fi
pass "git config --system unchanged after PADRE and HIJA --dry-run"
