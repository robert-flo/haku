#!/usr/bin/env bash
# Stage 1.3: pacman GPG keyring for omarchy-personal. Stateful stubs stand in
# for pacman-key, gpg, and curl so the case never touches the system keyring or
# network.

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

readonly TEST_KEY_ID="E954119B629B58F6"
readonly TEST_FPR="14EDEAC8B295BB30CA6249A9E954119B629B58F6"
readonly TEST_OLD_FPR="CD92AB07B1D24DC9A74EB60E76AFFCC217DB9FC4"
readonly TEST_BAD_FPR="AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"

stub_dir="$SANDBOX/keyring-stubs"
calls_dir="$SANDBOX/keyring-calls"
state_file="$SANDBOX/keyring.state"
vendored_key="$SANDBOX/vendored.pub.asc"
mkdir -p -- "$stub_dir" "$calls_dir"
printf 'stub-key\n' > "$vendored_key"

keyring_calls="$calls_dir/pacman-key.calls"
curl_calls="$calls_dir/curl.calls"

cat > "$stub_dir/gpg" << 'EOF'
#!/usr/bin/env bash
if [[ -n ${STUB_GPG_FPR:-} ]]; then
  printf 'fpr:::::::::%s:\n' "$STUB_GPG_FPR"
  exit 0
fi
printf 'fpr:::::::::%s:\n' "14EDEAC8B295BB30CA6249A9E954119B629B58F6"
EOF

cat > "$stub_dir/curl" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_CURL_CALLS"
out=""
while (($# > 0)); do
  if [[ $1 == "-o" ]]; then
    out="$2"
    shift 2
    continue
  fi
  shift
done
if [[ -n $out ]]; then
  printf 'downloaded-key\n' > "$out"
fi
EOF

cat > "$stub_dir/pacman-key" << 'EOF'
#!/usr/bin/env bash
cmd="${1:-}"
arg="${2:-}"

case "$cmd" in
  --list-keys)
    [[ -f $STUB_STATE_FILE ]] && grep -qx "$arg" "$STUB_STATE_FILE"
    ;;
  --finger)
    if [[ -n ${STUB_FINGER_OUTPUT:-} ]]; then
      printf '%s\n' "$STUB_FINGER_OUTPUT"
    else
      printf '      %s\n' "14ED EAC8 B295 BB30 CA62  49A9 E954 119B 629B 58F6"
    fi
    ;;
  --add)
    printf 'add %s\n' "$arg" >> "$STUB_KEYRING_CALLS"
    ;;
  --lsign-key)
    printf 'lsign %s\n' "$arg" >> "$STUB_KEYRING_CALLS"
    printf '%s\n' "E954119B629B58F6" >> "$STUB_STATE_FILE"
    ;;
  --delete)
    printf 'delete %s\n' "$arg" >> "$STUB_KEYRING_CALLS"
    if [[ -f $STUB_STATE_FILE ]]; then
      grep -vx "$arg" "$STUB_STATE_FILE" > "$STUB_STATE_FILE.new" || true
      mv -- "$STUB_STATE_FILE.new" "$STUB_STATE_FILE"
    fi
    ;;
  *)
    exit 1
    ;;
esac
EOF

cat > "$stub_dir/sudo" << 'EOF'
#!/usr/bin/env bash
exec "$@"
EOF

chmod +x -- "$stub_dir/gpg" "$stub_dir/curl" "$stub_dir/pacman-key" "$stub_dir/sudo"

run_keyring() {
  local dry_run="${1:-false}"
  shift

  # shellcheck disable=SC2016 # expanded by the inner bash -c process
  env \
    PATH="$stub_dir:$PATH" \
    VENDORED_KEY="$vendored_key" \
    STUB_STATE_FILE="$state_file" \
    STUB_KEYRING_CALLS="$keyring_calls" \
    STUB_CURL_CALLS="$curl_calls" \
    "$@" \
    bash -c '
      set -Eeuo pipefail
      HAKU_ROOT="$1"
      dry_run="$2"
      source "$HAKU_ROOT/runtime/lib/load.sh"
      source "$HAKU_ROOT/runtime/scripts/keyring.sh"
      DRY_RUN="$dry_run"
      keyring_main
      printf "CHANGES=%d\n" "$CHANGES"
    ' _ "$HAKU_ROOT" "$dry_run"
}

# 1. Dry-run when active key missing and retired key present: CHANGES=2, zero mutations.
printf '%s\n' "$TEST_OLD_FPR" > "$state_file"
: > "$keyring_calls"
: > "$curl_calls"
capture run_keyring true
assert_status "dry-run exits 0" 0
assert_has "dry-run counts add + delete" "$captured_stdout" "CHANGES=2"
assert_eq "dry-run does not mutate keyring" "0" "$(line_count "$keyring_calls")"
assert_eq "dry-run does not call curl" "0" "$(line_count "$curl_calls")"

# 2. Test de segunda corrida: run 1 adds/lsigns active key and deletes old key (CHANGES=2).
printf '%s\n' "$TEST_OLD_FPR" > "$state_file"
: > "$keyring_calls"
: > "$curl_calls"
capture run_keyring false
assert_status "run 1 exits 0" 0
assert_has "run 1 counts CHANGES=2" "$captured_stdout" "CHANGES=2"
assert_eq "run 1 performs add, lsign, delete" "3" "$(line_count "$keyring_calls")"
assert_has "run 1 adds vendored key" "$(< "$keyring_calls")" "add $vendored_key"
assert_has "run 1 lsigns active fingerprint" "$(< "$keyring_calls")" "lsign $TEST_FPR"
assert_has "run 1 deletes retired fingerprint" "$(< "$keyring_calls")" "delete $TEST_OLD_FPR"
assert_eq "run 1 skips curl when vendored key matches" "0" "$(line_count "$curl_calls")"

# Run 2: already converged -> CHANGES=0 and zero mutations.
: > "$keyring_calls"
: > "$curl_calls"
capture run_keyring false
assert_status "run 2 exits 0" 0
assert_has "run 2 reports CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_eq "run 2 performs zero keyring mutations" "0" "$(line_count "$keyring_calls")"
assert_eq "run 2 performs zero curl calls" "0" "$(line_count "$curl_calls")"

# 3. Existing key in keyring with wrong fingerprint aborts fail-fast.
printf '%s\n' "$TEST_KEY_ID" > "$state_file"
: > "$keyring_calls"
capture run_keyring false STUB_FINGER_OUTPUT="AAAA BBBB CCCC DDDD"
assert_status "mismatched keyring fingerprint aborts" 1
assert_stderr_has "mismatch error names KEY_ID" "$TEST_KEY_ID"
assert_eq "mismatch performs zero keyring mutations" "0" "$(line_count "$keyring_calls")"

# 4. Downloaded key with invalid fingerprint aborts before pacman-key --add.
: > "$state_file"
: > "$keyring_calls"
: > "$curl_calls"
capture run_keyring false STUB_GPG_FPR="$TEST_BAD_FPR"
assert_status "bad downloaded fingerprint aborts" 1
assert_stderr_has "bad fingerprint error reports invalid fingerprint" "$TEST_BAD_FPR"
assert_eq "bad download calls curl once" "1" "$(line_count "$curl_calls")"
assert_eq "bad download never mutates keyring" "0" "$(line_count "$keyring_calls")"
