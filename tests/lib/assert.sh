#!/usr/bin/env bash
# Shared helpers for the test cases: repository paths, a sandbox removed on
# exit, a fresh runtime process per scenario, and assertions that stop the
# case at the first miss.

set -Eeuo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
HAKU_ROOT="$(cd "$TESTS_DIR/.." && pwd -P)"
SANDBOX="$(mktemp -d)"
# shellcheck disable=SC2034 # HAKU_ROOT is read by the test cases
readonly TESTS_DIR HAKU_ROOT SANDBOX

# Scenarios read SANDBOX, and the runtime keeps TMPDIR inside it. LC_ALL pins
# the wording of the messages that the assertions match.
export SANDBOX TMPDIR="$SANDBOX/tmp" LC_ALL=C
mkdir -- "$TMPDIR"
trap 'chmod -R u+w -- "$SANDBOX" && rm -rf -- "$SANDBOX"' EXIT

# No scenario needs the workstation-converge duo or bootstrap tools installed,
# nor reaches the real sudoers directory or GitHub auth: stage 0.1 and stage
# 0.2a call these sandbox stubs, which report converged/authenticated state.
mkdir -- "$SANDBOX/duo-bin"
for stub_cmd in workstation-converge ravn-wt git-setup gh; do
  printf '%s\n' '#!/usr/bin/env bash' 'exit 0' > "$SANDBOX/duo-bin/$stub_cmd"
  chmod +x "$SANDBOX/duo-bin/$stub_cmd"
done
export WORKSTATION_CONVERGE_BIN="$SANDBOX/duo-bin/workstation-converge" \
  SUDOERS_D="$SANDBOX/sudoers.d" \
  BOOTSTRAP_GH_BIN="$SANDBOX/duo-bin/gh" \
  BOOTSTRAP_GIT_SETUP_BIN="$SANDBOX/duo-bin/git-setup" \
  PATH="$PATH:$SANDBOX/duo-bin"

pass() { printf '  ✓ %s\n' "$1"; }
fail() {
  printf '  ✗ %s\n' "$1" >&2
  exit 1
}
skip() { printf '  - %s (skipped: %s)\n' "$1" "$2"; }

is_test_root() {
  ((EUID == 0))
}

# Runs stdin as a scenario in a fresh process that loaded the runtime the way
# an entry does. Arguments go to env first, such as VAR=value or -u VAR.
with_runtime() {
  env "$@" bash "$TESTS_DIR/lib/with-runtime.sh"
}

# sandbox_data <name> <file>: copies the real data to $SANDBOX/<name>, replaces
# <file> with stdin, and prints the directory to pass as HAKU_DATA_DIR.
sandbox_data() {
  local dir="$SANDBOX/$1/.chezmoidata"

  if [[ ! -d $dir ]]; then
    mkdir -p -- "${dir%/*}"
    cp -R -- "$HAKU_ROOT/dotfiles/.chezmoidata" "$dir"
  fi
  cat > "$dir/$2"
  printf '%s\n' "$dir"
}

# Runs a command and keeps its stdout, stderr, and exit status for the
# assert_status, assert_stdout, and assert_stderr_has checks.
capture() {
  local status=0
  "$@" > "$SANDBOX/stdout" 2> "$SANDBOX/stderr" || status=$?
  captured_status=$status
  captured_stdout="$(< "$SANDBOX/stdout")"
  captured_stderr="$(< "$SANDBOX/stderr")"
}

assert_eq() {
  local label="$1"
  local expected="$2"
  local actual="$3"
  if [[ $actual != "$expected" ]]; then
    fail "$label: expected [$expected], got [$actual]"
  fi
  pass "$label"
}

assert_has() {
  local label="$1"
  local haystack="$2"
  local needle="$3"
  if [[ $haystack != *"$needle"* ]]; then
    fail "$label: [$needle] not found in [$haystack]"
  fi
  pass "$label"
}

assert_status() { assert_eq "$1 (exit status)" "$2" "$captured_status"; }
assert_stdout() { assert_eq "$1" "$2" "$captured_stdout"; }
assert_stderr_has() { assert_has "$1" "$captured_stderr" "$2"; }

assert_missing() {
  if [[ -e $2 || -L $2 ]]; then
    fail "$1: $2 still exists"
  fi
  pass "$1"
}

assert_exists() {
  if [[ ! -e $2 ]]; then
    fail "$1: $2 does not exist"
  fi
  pass "$1"
}

# Prints the number of lines in a file, or 0 if it does not exist.
count_lines() {
  local file="$1"
  local count=0
  if [[ -f $file ]]; then
    count="$(wc -l < "$file")"
  fi
  printf '%s\n' "$((count))"
}

# Verifies that the last captured stdout reported CHANGES=<expected>.
assert_changes() {
  local label="$1"
  local expected="$2"
  assert_has "$label" "$captured_stdout" "CHANGES=$expected"
}

# Runs a command twice, expecting exit 0 on both runs and identical stdout and
# stderr between run 1 and run 2.
assert_identical_runs() {
  local label="$1"
  shift
  local first_stdout=""
  local first_stderr=""

  capture "$@"
  assert_status "$label (run 1)" 0
  first_stdout="$captured_stdout"
  first_stderr="$captured_stderr"

  capture "$@"
  assert_status "$label (run 2)" 0
  assert_eq "$label (identical stdout)" "$first_stdout" "$captured_stdout"
  assert_eq "$label (identical stderr)" "$first_stderr" "$captured_stderr"
}
