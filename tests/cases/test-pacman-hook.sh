#!/usr/bin/env bash
# Stages 1.6–1.8: pre-refresh pacman hook, pacman.conf convergence, and
# conditional pacman -Sy sync. Runs entirely inside SANDBOX with a stubbed
# pacman binary.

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

stub_dir="$SANDBOX/pacman-hook-stubs"
hook_dir="$SANDBOX/hooks"
pacman_d="$SANDBOX/pacman.d"
pacman_conf="$SANDBOX/pacman.conf"
sync_db="$SANDBOX/haku-arch.db"
pacman_calls="$SANDBOX/pacman.calls"
mkdir -p -- "$stub_dir" "$pacman_d"

hook_file="$hook_dir/10-haku-arch"
dev_flag="$pacman_d/haku-arch-dev.flag"
dropin="$pacman_d/haku-arch.conf"

cat > "$stub_dir/pacman" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_PACMAN_CALLS"
if [[ ${1:-} == "-Sy" ]]; then
  touch -- "$STUB_SYNC_DB"
fi
EOF
cat > "$stub_dir/sudo" << 'EOF'
#!/usr/bin/env bash
exec "$@"
EOF
chmod +x -- "$stub_dir/pacman" "$stub_dir/sudo"

write_legacy_conf() {
  cat > "$pacman_conf" << 'EOF'
[options]
HoldPkg = pacman glibc

[haku-arch]
SigLevel = Optional TrustAll
Server = https://old.example.invalid/$arch

[omarchy]
Server = https://pkgs.omarchy.org/$arch

[core]
Include = /etc/pacman.d/mirrorlist
EOF
}

run_pacman_hook() {
  local role="$1"
  local dry_run="${2:-false}"

  # shellcheck disable=SC2016 # expanded by the inner bash -c process
  env \
    PATH="$stub_dir:$PATH" \
    PACMAN_CONF="$pacman_conf" \
    PACMAN_D="$pacman_d" \
    PACMAN_HOOK_DIR="$hook_dir" \
    PACMAN_SYNC_DB="$sync_db" \
    STUB_PACMAN_CALLS="$pacman_calls" \
    STUB_SYNC_DB="$sync_db" \
    bash -c '
      set -Eeuo pipefail
      HAKU_ROOT="$1"
      role="$2"
      dry_run="$3"
      source "$HAKU_ROOT/runtime/lib/load.sh"
      source "$HAKU_ROOT/runtime/scripts/pacman-hook.sh"
      ROLE="$role"
      DRY_RUN="$dry_run"
      pacman_hook_main
      printf "CHANGES=%d\n" "$CHANGES"
      printf "PACMAN_CONFIG_CHANGED=%s\n" "$PACMAN_CONFIG_CHANGED"
    ' _ "$HAKU_ROOT" "$role" "$dry_run"
}

# 1. Dry-run (padre): simulates hook against temp pacman.conf, prints diff -u, zero mutations.
write_legacy_conf
printf '[haku-arch]\n' > "$dropin"
touch "$dev_flag"
: > "$pacman_calls"
rm -f -- "$hook_file" "$sync_db"

capture run_pacman_hook padre true
assert_status "dry-run exits 0" 0
assert_has "dry-run counts hook + conf + sync (CHANGES=3)" "$captured_stdout" "CHANGES=3"
assert_has "dry-run prints unified diff header" "$captured_stdout" "--- $pacman_conf"
assert_has "dry-run diff inserts Include" "$captured_stdout" "+Include = $dropin"
assert_has "dry-run diff inserts IgnorePkg for padre" "$captured_stdout" "+IgnorePkg = omarchy-dev omarchy-settings-dev"
assert_has "dry-run diff removes legacy inline section" "$captured_stdout" "-[haku-arch]"
assert_eq "dry-run never calls pacman -Sy" "0" "$(line_count "$pacman_calls")"
if [[ -e $hook_file || -e $sync_db ]]; then
  fail "dry-run must not create hook or sync db"
fi
pass "dry-run left hook and sync db untouched"

# 2. Test de segunda corrida (padre): run 1 converges all 3 stages; run 2 has CHANGES=0.
: > "$pacman_calls"
capture run_pacman_hook padre false
assert_status "run 1 exits 0" 0
assert_has "run 1 counts CHANGES=3" "$captured_stdout" "CHANGES=3"
assert_has "run 1 sets PACMAN_CONFIG_CHANGED=true" "$captured_stdout" "PACMAN_CONFIG_CHANGED=true"
assert_exists "run 1 installed hook" "$hook_file"
assert_eq "hook mode is 755" "755" "$(stat -c '%a' "$hook_file")"
assert_has "converged conf includes drop-in" "$(< "$pacman_conf")" "Include = $dropin"
assert_has "converged conf has IgnorePkg" "$(< "$pacman_conf")" "IgnorePkg = omarchy-dev omarchy-settings-dev"
if grep -qE '^[[:space:]]*\[haku-arch\]' "$pacman_conf"; then
  fail "legacy inline [haku-arch] section was not removed"
fi
pass "legacy inline [haku-arch] section removed"
assert_eq "run 1 called pacman -Sy once" "1" "$(line_count "$pacman_calls")"

conf_mtime="$(stat -c '%Y' "$pacman_conf")"
hook_mtime="$(stat -c '%Y' "$hook_file")"
: > "$pacman_calls"

capture run_pacman_hook padre false
assert_status "run 2 exits 0" 0
assert_has "run 2 reports CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_has "run 2 keeps PACMAN_CONFIG_CHANGED=false" "$captured_stdout" "PACMAN_CONFIG_CHANGED=false"
assert_eq "run 2 makes zero pacman -Sy calls" "0" "$(line_count "$pacman_calls")"
assert_eq "run 2 leaves hook mtime untouched" "$hook_mtime" "$(stat -c '%Y' "$hook_file")"
assert_eq "run 2 leaves pacman.conf mtime untouched" "$conf_mtime" "$(stat -c '%Y' "$pacman_conf")"

# 3. hija mode (no dev flag): inserts Include before [core] and omits IgnorePkg.
rm -f -- "$dev_flag" "$sync_db"
cat > "$pacman_conf" << 'EOF'
[options]
HoldPkg = pacman glibc

[core]
Include = /etc/pacman.d/mirrorlist
EOF
: > "$pacman_calls"

capture run_pacman_hook hija false
assert_status "hija run exits 0" 0
assert_has "hija conf includes drop-in" "$(< "$pacman_conf")" "Include = $dropin"
if grep -q 'IgnorePkg' "$pacman_conf"; then
  fail "hija mode must not insert IgnorePkg without dev flag"
fi
pass "hija mode omitted IgnorePkg without dev flag"
assert_eq "hija run synced missing db once" "1" "$(line_count "$pacman_calls")"

# Ola 1 (#66): Atomic & idempotent migration from legacy [omarchy-personal] to [haku-arch]
legacy_conf="$SANDBOX/legacy-pacman.conf"
cat > "$legacy_conf" << 'CONF'
[options]
HoldPkg = pacman glibc

[omarchy-personal]
SigLevel = Required DatabaseOptional
Server = https://rf-2027.github.io/omarchy-personal-repo/stable/$arch

Include = /etc/pacman.d/omarchy-personal.conf

[omarchy]
Include = /etc/pacman.d/omarchy-mirrorlist

[core]
Include = /etc/pacman.d/mirrorlist
CONF

env PACMAN_CONF="$legacy_conf" PACMAN_D="$SANDBOX/pacman.d" DROPIN_PATH="$SANDBOX/pacman.d/haku-arch.conf" DEV_FLAG="$SANDBOX/pacman.d/haku-arch-dev.flag" \
  bash "$hook_file"
assert_eq "legacy [omarchy-personal] section removed" "0" "$(grep -c 'omarchy-personal' "$legacy_conf" || true)"
assert_eq "new haku-arch Include inserted once" "1" "$(grep -cF "Include = $SANDBOX/pacman.d/haku-arch.conf" "$legacy_conf")"

before_sha="$(sha256sum "$legacy_conf" | awk '{print $1}')"
env PACMAN_CONF="$legacy_conf" PACMAN_D="$SANDBOX/pacman.d" DROPIN_PATH="$SANDBOX/pacman.d/haku-arch.conf" DEV_FLAG="$SANDBOX/pacman.d/haku-arch-dev.flag" \
  bash "$hook_file"
after_sha="$(sha256sum "$legacy_conf" | awk '{print $1}')"
assert_eq "2nd migration pass is byte-identical (100% idempotent)" "$before_sha" "$after_sha"
