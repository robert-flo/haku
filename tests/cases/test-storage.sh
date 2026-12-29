#!/usr/bin/env bash
# Stages 1.1 and 1.2: base system packages (acl, git) and $ZROOT convergence
# via the shared_dir duo. Stubs stand in for pacman, stat, getfacl, and
# shared_dir so the test never touches system directories or packages.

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

stub_dir="$SANDBOX/storage-stubs"
calls_dir="$SANDBOX/storage-calls"
state_file="$SANDBOX/storage.state"
mkdir -p -- "$stub_dir" "$calls_dir"

pacman_calls="$calls_dir/pacman.calls"
shared_dir_calls="$calls_dir/shared_dir.calls"

# Stateful stubs:
#   packages:installed -> pacman -Q succeeds
#   owner:<u:g>        -> stat -c %U:%G returns <u:g>
#   mode:<octal>       -> stat -c %a returns <octal>
#   acls:ok            -> getfacl returns required wheel ACLs
cat > "$stub_dir/pacman" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_PACMAN_CALLS"
if [[ ${1:-} == "-Q" ]]; then
  if [[ -f $STUB_STATE_FILE ]] && grep -qx 'packages:installed' "$STUB_STATE_FILE"; then
    exit 0
  fi
  exit 1
fi
if [[ ${1:-} == "-S" ]]; then
  printf 'packages:installed\n' >> "$STUB_STATE_FILE"
  exit 0
fi
exit 1
EOF

cat > "$stub_dir/stat" << 'EOF'
#!/usr/bin/env bash
if [[ ${1:-} == "-c" ]]; then
  case "${2:-}" in
    %U:%G)
      grep '^owner:' "$STUB_STATE_FILE" 2> /dev/null | tail -n 1 | cut -d: -f2- || printf 'nobody:nobody\n'
      exit 0
      ;;
    %a)
      grep '^mode:' "$STUB_STATE_FILE" 2> /dev/null | tail -n 1 | cut -d: -f2- || printf '0755\n'
      exit 0
      ;;
  esac
fi
exec /usr/bin/stat "$@"
EOF

cat > "$stub_dir/getfacl" << 'EOF'
#!/usr/bin/env bash
if [[ -f $STUB_STATE_FILE ]] && grep -qx 'acls:ok' "$STUB_STATE_FILE"; then
  cat << 'ACL'
user::rwx
group::rwx
group:wheel:rwx
mask::rwx
other::---
default:user::rwx
default:group::rwx
default:group:wheel:rwx
default:mask::rwx
default:other::---
ACL
  exit 0
fi
cat << 'ACL'
user::rwx
group::rwx
other::---
ACL
EOF

cat > "$stub_dir/shared_dir" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_SHARED_DIR_CALLS"
target="${*: -1}"
mkdir -p -- "$target"
cat > "$STUB_STATE_FILE.new" << 'STATE'
owner:root:wheel
mode:2770
acls:ok
STATE
if [[ -f $STUB_STATE_FILE ]] && grep -qx 'packages:installed' "$STUB_STATE_FILE"; then
  printf 'packages:installed\n' >> "$STUB_STATE_FILE.new"
fi
mv -- "$STUB_STATE_FILE.new" "$STUB_STATE_FILE"
EOF

cat > "$stub_dir/sudo" << 'EOF'
#!/usr/bin/env bash
exec "$@"
EOF

chmod +x -- "$stub_dir/pacman" "$stub_dir/stat" "$stub_dir/getfacl" "$stub_dir/shared_dir" "$stub_dir/sudo"

run_storage() {
  local zroot="$1"
  local dry_run="${2:-false}"
  shift 2

  # shellcheck disable=SC2016 # expanded by the inner bash -c process
  env \
    PATH="$stub_dir:$PATH" \
    ZROOT="$zroot" \
    STORAGE_BIN="$stub_dir/shared_dir" \
    STUB_PACMAN_CALLS="$pacman_calls" \
    STUB_SHARED_DIR_CALLS="$shared_dir_calls" \
    STUB_STATE_FILE="$state_file" \
    "$@" \
    bash -c '
      set -Eeuo pipefail
      HAKU_ROOT="$1"
      dry_run="$2"
      source "$HAKU_ROOT/runtime/lib/load.sh"
      source "$HAKU_ROOT/runtime/scripts/storage.sh"
      DRY_RUN="$dry_run"
      storage_main
      printf "CHANGES=%d\n" "$CHANGES"
    ' _ "$HAKU_ROOT" "$dry_run"
}

# 1. Dry-run when missing packages and $ZROOT: reports CHANGES=2 without mutating.
zroot_dry="$SANDBOX/z-dry"
: > "$pacman_calls"
: > "$shared_dir_calls"
: > "$state_file"
capture run_storage "$zroot_dry" true
assert_status "dry-run exits 0" 0
assert_has "dry-run counts missing packages and missing zroot" "$captured_stdout" "CHANGES=2"
assert_eq "dry-run does not install packages" "1" "$(line_count "$pacman_calls")"
assert_eq "dry-run does not call shared_dir" "0" "$(line_count "$shared_dir_calls")"
if [[ -d $zroot_dry ]]; then
  fail "dry-run must not create $zroot_dry"
fi
pass "dry-run did not create $zroot_dry"

# 2. Test de segunda corrida: first run converges (CHANGES=2); second run has CHANGES=0 and zero mutations.
zroot_real="$SANDBOX/z-real"
: > "$pacman_calls"
: > "$shared_dir_calls"
: > "$state_file"
capture run_storage "$zroot_real" false
assert_status "first run exits 0" 0
assert_has "first run records two changes" "$captured_stdout" "CHANGES=2"
assert_eq "first run invokes shared_dir once" "1" "$(line_count "$shared_dir_calls")"
assert_has "first run invokes shared_dir with --no-monitoring and --owner root" "$(< "$shared_dir_calls")" "--no-monitoring --owner root $zroot_real"
if [[ ! -d $zroot_real ]]; then
  fail "first run did not create $zroot_real"
fi
pass "first run created $zroot_real"

: > "$pacman_calls"
: > "$shared_dir_calls"
capture run_storage "$zroot_real" false
assert_status "second run exits 0" 0
assert_has "second run reports CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_eq "second run only queries pacman -Q" "1" "$(line_count "$pacman_calls")"
assert_eq "second run never calls shared_dir" "0" "$(line_count "$shared_dir_calls")"

# 3. Partial drift on existing $ZROOT: counts +1 per drifted property (matching onboard-machine.sh).
cat > "$state_file" << 'STATE'
packages:installed
owner:root:wheel
mode:0755
STATE
: > "$pacman_calls"
: > "$shared_dir_calls"
capture run_storage "$zroot_real" false
assert_status "partial drift run exits 0" 0
assert_has "partial drift counts mode + ACLs separately (CHANGES=2)" "$captured_stdout" "CHANGES=2"
assert_eq "partial drift converges via shared_dir once" "1" "$(line_count "$shared_dir_calls")"

# 4. Incompatible storage.yaml overrides abort fail-fast.
capture run_storage "$zroot_real" false STORAGE_GROUP=staff
assert_status "incompatible storage.group aborts" 1
assert_stderr_has "group error explains aur-shared_dir constraint" "wheel"

capture run_storage "$zroot_real" false STORAGE_MODE=0755
assert_status "incompatible storage.mode aborts" 1
assert_stderr_has "mode error explains aur-shared_dir constraint" "2770"

# 5. Missing shared_dir binary aborts fail-fast when convergence is needed.
: > "$state_file"
# shellcheck disable=SC2016 # expanded by the inner bash -c process
capture env \
  PATH="$stub_dir:$PATH" \
  ZROOT="$SANDBOX/z-missing-bin" \
  STORAGE_BIN="$SANDBOX/does-not-exist/shared_dir" \
  STUB_PACMAN_CALLS="$pacman_calls" \
  STUB_SHARED_DIR_CALLS="$shared_dir_calls" \
  STUB_STATE_FILE="$state_file" \
  DRY_RUN=false \
  bash -c '
    set -Eeuo pipefail
    HAKU_ROOT="$1"
    source "$HAKU_ROOT/runtime/lib/load.sh"
    source "$HAKU_ROOT/runtime/scripts/storage.sh"
    storage_main
  ' _ "$HAKU_ROOT"
assert_status "missing shared_dir binary aborts" 1
assert_stderr_has "missing shared_dir error names etapa 00-duos" "00-duos"
