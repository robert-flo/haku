#!/usr/bin/env bash
# Stage 0.2a: bootstrap prerequisites (ravn-git-bare-clone, git-setup) and
# GitHub CLI authentication through git-setup. Stubs stand in for pacman, git,
# makepkg, gh, and git-setup, so the case never installs packages or touches
# real GitHub credentials.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

# capture and the assertions share these variables. Shellcheck does not follow
# the sourced helper, so declare them here.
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

clone_count() {
  local file="$1"
  local count=0

  if [[ -f $file ]]; then
    count="$(grep -c '^clone ' "$file" || true)"
  fi
  printf '%s\n' "$count"
}

ls_remote_count() {
  local file="$1"
  local count=0

  if [[ -f $file ]]; then
    count="$(grep -c '^ls-remote ' "$file" || true)"
  fi
  printf '%s\n' "$count"
}

# Build a clean PATH without $SANDBOX/duo-bin so bootstrap scenarios control
# exactly which tool binaries exist.
base_path="${PATH//:$SANDBOX\/duo-bin/}"
base_path="${base_path//$SANDBOX\/duo-bin:/}"

stub_dir="$SANDBOX/bootstrap-stubs"
install_bin="$SANDBOX/installed-bin"
state_dir="$SANDBOX/bootstrap-state"
pacman_db="$SANDBOX/bootstrap-pacman.db"
calls_dir="$SANDBOX/calls"
mkdir -p -- "$stub_dir" "$install_bin" "$pacman_db" "$calls_dir"

pacman_calls="$calls_dir/pacman.calls"
git_calls="$calls_dir/git.calls"
makepkg_calls="$calls_dir/makepkg.calls"
sudo_calls="$calls_dir/sudo.calls"
git_setup_calls="$calls_dir/git-setup.calls"
gh_calls="$calls_dir/gh.calls"
last_build_dir="$calls_dir/last-build-dir"

cat > "$stub_dir/pacman" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_PACMAN_CALLS"
if [[ ${1:-} == "-Q" ]]; then
  pkg="${2:-}"
  if [[ -f "$STUB_PACMAN_DB/$pkg" ]]; then
    printf '%s %s\n' "$pkg" "$(< "$STUB_PACMAN_DB/$pkg")"
    exit 0
  fi
  for missing in ${STUB_MISSING_PREREQS:-}; do
    if [[ $pkg == "$missing" ]]; then
      exit 1
    fi
  done
  if [[ -n ${STUB_MISSING_PACKAGES:-} ]]; then
    for missing_pkg in $STUB_MISSING_PACKAGES; do
      if [[ $pkg == "$missing_pkg" ]]; then
        exit 1
      fi
    done
  fi
  printf '%s 1.0.0-1\n' "$pkg"
  exit 0
fi
if [[ -n ${STUB_PACMAN_FAILS:-} ]]; then
  exit 1
fi
exit 0
EOF

cat > "$stub_dir/vercmp" << 'EOF'
#!/usr/bin/env bash
if [[ $1 == "$2" ]]; then echo 0; elif [[ $(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n1) == "$1" ]]; then echo -1; else echo 1; fi
EOF

cat > "$stub_dir/sudo" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_SUDO_CALLS"
if [[ ${1:-} == "-u" ]]; then
  shift 2
fi
exec "$@"
EOF

cat > "$stub_dir/git" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_GIT_CALLS"
if [[ ${1:-} == "ls-remote" ]]; then
  if [[ -n ${STUB_LS_REMOTE_FAILS:-} ]]; then
    exit 128
  fi
  printf '%s\t%s\n' "${STUB_REMOTE_SHA:-aaaa1111bbbb2222cccc3333dddd4444eeee5555}" "${@: -1}"
  exit 0
fi
if [[ -n ${STUB_GIT_FAILS:-} ]]; then
  exit 1
fi
dest="${@: -1}"
mkdir -p -- "$dest"
printf '%s\n' "$(dirname -- "$dest")" > "$STUB_LAST_BUILD_DIR"
pkg_name="${dest##*/}"
printf '%s\n' "pkgname=$pkg_name" "pkgver=${STUB_PKGVER:-1.0.0}" 'pkgrel=1' > "$dest/PKGBUILD"
EOF

cat > "$stub_dir/makepkg" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_MAKEPKG_CALLS"
if [[ -n ${STUB_MAKEPKG_FAILS:-} ]]; then
  exit 1
fi
if [[ -f PKGBUILD ]]; then
  # shellcheck disable=SC1091
  source ./PKGBUILD
  printf '%s-%s\n' "$pkgver" "$pkgrel" > "$STUB_PACMAN_DB/$pkgname"
fi
if [[ -n ${STUB_INSTALL_BINARY:-} ]]; then
  printf '%s\n' '#!/usr/bin/env bash' 'exit 0' > "$STUB_INSTALL_BINARY"
  chmod +x "$STUB_INSTALL_BINARY"
fi
EOF

cat > "$stub_dir/gh" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_GH_CALLS"
if [[ ${1:-} == "auth" && ${2:-} == "status" ]]; then
  if [[ -f ${STUB_GH_AUTH_FILE:-} ]]; then
    exit 0
  fi
  exit 1
fi
exit 0
EOF

cat > "$stub_dir/git-setup" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_GIT_SETUP_CALLS"
if [[ ${1:-} == "setup" && -n ${STUB_GIT_SETUP_SUBCMD_FAILS:-} ]]; then
  exit 1
fi
if [[ -z ${1:-} && -n ${STUB_GIT_SETUP_MENU_FAILS:-} ]]; then
  exit 1
fi
if [[ -n ${STUB_GIT_SETUP_AUTH_ON_SUCCESS:-} && -n ${STUB_GH_AUTH_FILE:-} ]]; then
  printf 'authenticated\n' > "$STUB_GH_AUTH_FILE"
fi
exit 0
EOF

chmod +x \
  "$stub_dir/pacman" \
  "$stub_dir/vercmp" \
  "$stub_dir/sudo" \
  "$stub_dir/git" \
  "$stub_dir/makepkg" \
  "$stub_dir/gh" \
  "$stub_dir/git-setup"

reset_state() {
  rm -rf -- "$state_dir" "$pacman_db"
  mkdir -p -- "$pacman_db"
}

reset_calls() {
  rm -f -- \
    "$pacman_calls" \
    "$git_calls" \
    "$makepkg_calls" \
    "$sudo_calls" \
    "$git_setup_calls" \
    "$gh_calls" \
    "$last_build_dir" \
    "$SANDBOX/gh-authenticated" \
    "$install_bin/fake-wt" \
    "$install_bin/fake-git-setup"
}

stage() {
  reset_calls
  with_runtime \
    PATH="$stub_dir:$install_bin:$base_path" \
    PACKAGING_STATE_DIR="$state_dir" \
    STUB_PACMAN_DB="$pacman_db" \
    STUB_PACMAN_CALLS="$pacman_calls" \
    STUB_GIT_CALLS="$git_calls" \
    STUB_MAKEPKG_CALLS="$makepkg_calls" \
    STUB_SUDO_CALLS="$sudo_calls" \
    STUB_GIT_SETUP_CALLS="$git_setup_calls" \
    STUB_GH_CALLS="$gh_calls" \
    STUB_LAST_BUILD_DIR="$last_build_dir" \
    STUB_GH_AUTH_FILE="$SANDBOX/gh-authenticated" \
    BOOTSTRAP_GH_BIN="$stub_dir/gh" \
    BOOTSTRAP_GIT_SETUP_BIN="$stub_dir/git-setup" \
    "$@"
}

# Settings validation and overrides.
sandbox_data missing-bootstrap-tools bootstrap.yaml > "$SANDBOX/missing-bootstrap-tools.dir" << 'EOF'
bootstrap:
  prereq_packages: [git, base-devel]
  gh_bin: gh
  git_setup_bin: git-setup
  git_setup_subcommand: setup
  tty_device: /dev/tty
EOF
missing_tools_dir="$(< "$SANDBOX/missing-bootstrap-tools.dir")"
capture with_runtime HAKU_DATA_DIR="$missing_tools_dir" << 'EOF'
printf 'resumed\n'
EOF
assert_status "missing bootstrap.tools aborts" 1
assert_stderr_has "the missing bootstrap setting is named" "bootstrap.tools"
assert_stderr_has "the missing bootstrap file is named" "bootstrap.yaml"

capture with_runtime \
  -u BOOTSTRAP_GH_BIN -u BOOTSTRAP_GIT_SETUP_BIN -u BOOTSTRAP_TTY \
  BOOTSTRAP_GIT_SETUP_SUBCOMMAND=forged << 'EOF'
printf '%s\n' "$BOOTSTRAP_GH_BIN" "$BOOTSTRAP_GIT_SETUP_BIN" "$BOOTSTRAP_GIT_SETUP_SUBCOMMAND" "$BOOTSTRAP_TTY"
EOF
assert_status "bootstrap defaults come from bootstrap.yaml and fixed subcommand ignores env" 0
assert_stdout "bootstrap defaults match bootstrap.yaml" $'gh\ngit-setup\nsetup\n/dev/tty'

# Stateful Run 1 (missing package) -> installs prereqs, clones, builds, records SHA.
reset_state
capture stage \
  STUB_MISSING_PACKAGES="ravn-git-bare-clone" \
  STUB_MISSING_PREREQS="base-devel" \
  STUB_PKGVER="1.0.0" \
  STUB_REMOTE_SHA="1111111111111111111111111111111111111111" \
  STUB_INSTALL_BINARY="$install_bin/fake-wt" << 'EOF'
as_invoker_log="$SANDBOX/as-invoker.calls"
as_invoker() {
  printf '%s\n' "$*" >> "$as_invoker_log"
  env "$@"
}
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt" "HEAD"
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "run 1: missing bootstrap tool installs cleanly" 0
assert_has "run 1: installing a bootstrap tool increments CHANGES" "$captured_stdout" "CHANGES=1"
assert_has "run 1: only missing prereq package is passed to pacman -S" "$(< "$pacman_calls")" "-S --needed --noconfirm base-devel"
assert_eq "run 1: ls-remote runs once" 1 "$(ls_remote_count "$git_calls")"
assert_eq "run 1: git clone runs once" 1 "$(clone_count "$git_calls")"
assert_eq "run 1: makepkg runs once" 1 "$(line_count "$makepkg_calls")"
assert_has "run 1: makepkg runs with syncdeps install needed noconfirm" "$(< "$makepkg_calls")" "--syncdeps --install --needed --noconfirm"
assert_has "run 1: makepkg runs through as_invoker (never as root)" "$(< "$SANDBOX/as-invoker.calls")" "makepkg --syncdeps --install --needed --noconfirm"
assert_has "run 1: git clone runs through as_invoker" "$(< "$SANDBOX/as-invoker.calls")" "git clone --quiet --depth 1"
assert_eq "run 1: recorded SHA is stored" "1111111111111111111111111111111111111111" "$(< "$state_dir/ravn-git-bare-clone.sha")"
assert_missing "temporary build directory is removed on exit" "$(< "$last_build_dir")"

# Stateful Run 2 (same remote SHA) -> CHANGES=0, 0 git clone, 0 makepkg, state unchanged.
state_mtime_before="$(stat -c %Y.%N "$state_dir/ravn-git-bare-clone.sha")"
capture stage \
  STUB_PKGVER="1.0.0" \
  STUB_REMOTE_SHA="1111111111111111111111111111111111111111" << 'EOF'
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt" "HEAD"
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "run 2: unchanged remote SHA succeeds" 0
assert_has "run 2: keeps CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "run 2: ls-remote runs once" 1 "$(ls_remote_count "$git_calls")"
assert_eq "run 2: zero git clones" 0 "$(clone_count "$git_calls")"
assert_eq "run 2: zero makepkg calls" 0 "$(line_count "$makepkg_calls")"
assert_eq "run 2: state file unchanged" "$state_mtime_before" "$(stat -c %Y.%N "$state_dir/ravn-git-bare-clone.sha")"
if grep -q -- '-S --needed' "$pacman_calls"; then
  fail "pacman -S must not run when tool is already up to date"
fi
pass "run 2: pacman -S is skipped"

# Remote SHA changed with same PKGBUILD -> clones, does not build, updates SHA.
capture stage \
  STUB_PKGVER="1.0.0" \
  STUB_REMOTE_SHA="2222222222222222222222222222222222222222" << 'EOF'
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt" "HEAD"
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "new SHA with same PKGBUILD succeeds" 0
assert_has "new SHA with same PKGBUILD keeps CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "new SHA with same PKGBUILD clones once" 1 "$(clone_count "$git_calls")"
assert_eq "new SHA with same PKGBUILD skips makepkg" 0 "$(line_count "$makepkg_calls")"
assert_eq "new SHA with same PKGBUILD records new SHA" "2222222222222222222222222222222222222222" "$(< "$state_dir/ravn-git-bare-clone.sha")"

# Remote SHA changed with newer PKGBUILD -> clones, builds, updates SHA.
capture stage \
  STUB_PKGVER="1.1.0" \
  STUB_REMOTE_SHA="3333333333333333333333333333333333333333" \
  STUB_INSTALL_BINARY="$install_bin/fake-wt" << 'EOF'
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt" "HEAD"
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "new SHA with newer PKGBUILD succeeds" 0
assert_has "new SHA with newer PKGBUILD counts one change" "$captured_stdout" "CHANGES=1"
assert_eq "new SHA with newer PKGBUILD clones once" 1 "$(clone_count "$git_calls")"
assert_eq "new SHA with newer PKGBUILD builds once" 1 "$(line_count "$makepkg_calls")"
assert_eq "new SHA with newer PKGBUILD records new SHA" "3333333333333333333333333333333333333333" "$(< "$state_dir/ravn-git-bare-clone.sha")"

# Dry-run: missing package counts a change with ls-remote only, 0 clone, 0 state write.
reset_state
capture stage STUB_MISSING_PACKAGES="ravn-git-bare-clone" << 'EOF'
DRY_RUN=true
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt" "HEAD"
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "missing bootstrap tool in dry-run succeeds" 0
assert_has "missing bootstrap tool in dry-run counts one change" "$captured_stdout" "CHANGES=1"
assert_eq "dry-run runs ls-remote once" 1 "$(ls_remote_count "$git_calls")"
assert_eq "dry-run never clones" 0 "$(clone_count "$git_calls")"
assert_eq "dry-run never calls makepkg" 0 "$(line_count "$makepkg_calls")"
assert_missing "dry-run never writes state" "$state_dir/ravn-git-bare-clone.sha"

# ls-remote fails with installed package -> [WARN], CHANGES=0, continues.
capture stage STUB_LS_REMOTE_FAILS=1 << 'EOF'
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt" "HEAD"
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "ls-remote failure with installed bootstrap tool succeeds" 0
assert_has "ls-remote failure with installed bootstrap tool keeps CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_stderr_has "ls-remote failure with installed bootstrap tool warns visibly" "[WARN]"
assert_eq "ls-remote failure with installed bootstrap tool never clones" 0 "$(clone_count "$git_calls")"

# Real run when all prereqs exist: pacman -S is not called.
reset_state
capture stage STUB_MISSING_PACKAGES="ravn-git-bare-clone" STUB_INSTALL_BINARY="$install_bin/fake-wt" << 'EOF'
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt" "HEAD"
EOF
assert_status "install with prereqs already present succeeds" 0
if grep -q -- '-S --needed' "$pacman_calls"; then
  fail "pacman -S must not run when all prereqs are already installed"
fi
pass "pacman -S is skipped when all prereqs are installed"

# Fail-fast: pacman, git clone, makepkg, or missing binary after install.
reset_state
capture stage STUB_MISSING_PACKAGES="ravn-git-bare-clone" STUB_MISSING_PREREQS="git" STUB_PACMAN_FAILS=1 << 'EOF'
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt" "HEAD"
EOF
assert_status "failing pacman prereq install aborts" 1
assert_stderr_has "failing pacman prereq reports missing package" "No se pudieron instalar los prerrequisitos de bootstrap: git"
assert_eq "failing pacman never clones" 0 "$(clone_count "$git_calls")"

reset_state
capture stage STUB_MISSING_PACKAGES="ravn-git-bare-clone" STUB_GIT_FAILS=1 << 'EOF'
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt" "HEAD"
EOF
assert_status "failing git clone aborts" 1
assert_stderr_has "failing git clone reports repo URL" "No se pudo clonar el empaquetado de ravn-git-bare-clone"
assert_eq "failing git clone never runs makepkg" 0 "$(line_count "$makepkg_calls")"

reset_state
capture stage STUB_MISSING_PACKAGES="ravn-git-bare-clone" STUB_MAKEPKG_FAILS=1 << 'EOF'
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt" "HEAD"
EOF
assert_status "failing makepkg aborts" 1
assert_stderr_has "failing makepkg is reported" "No se pudo construir e instalar ravn-git-bare-clone con makepkg"
assert_missing "build directory is cleaned up after makepkg failure" "$(< "$last_build_dir")"

reset_state
capture stage STUB_MISSING_PACKAGES="ravn-git-bare-clone" << 'EOF'
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt" "HEAD"
EOF
assert_status "missing binary after makepkg aborts" 1
assert_stderr_has "missing binary after makepkg is reported" "fake-wt no quedó disponible"

# ensure_bootstrap_tools reads tools as a list from bootstrap.yaml.
sandbox_data custom-bootstrap-tools bootstrap.yaml > "$SANDBOX/custom-bootstrap-tools.dir" << 'EOF'
bootstrap:
  prereq_packages: [git, base-devel]
  tools:
    - package: pkg-a
      repo: https://example.invalid/a.git
      binary: fake-wt
      ref: refs/heads/main
    - package: pkg-b
      repo: https://example.invalid/b.git
      binary: fake-git-setup
      ref: HEAD
  gh_bin: gh
  git_setup_bin: git-setup
  git_setup_subcommand: setup
  tty_device: /dev/tty
EOF
custom_tools_dir="$(< "$SANDBOX/custom-bootstrap-tools.dir")"

reset_state
capture stage HAKU_DATA_DIR="$custom_tools_dir" STUB_MISSING_PACKAGES="pkg-a pkg-b" << 'EOF'
DRY_RUN=true
ensure_bootstrap_tools
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "ensure_bootstrap_tools iterates custom bootstrap.yaml tools" 0
assert_has "ensure_bootstrap_tools counts both missing tools" "$captured_stdout" "CHANGES=2"
assert_has "ensure_bootstrap_tools processes pkg-a" "$captured_stdout" "pkg-a"
assert_has "ensure_bootstrap_tools processes pkg-b" "$captured_stdout" "pkg-b"
assert_has "ensure_bootstrap_tools queries pkg-a configured ref" "$(< "$git_calls")" "ls-remote -- https://example.invalid/a.git refs/heads/main"
assert_has "ensure_bootstrap_tools queries pkg-b configured ref" "$(< "$git_calls")" "ls-remote -- https://example.invalid/b.git HEAD"

# ensure_gh_auth: already authenticated.
capture stage << 'EOF'
printf 'authenticated\n' > "$STUB_GH_AUTH_FILE"
ensure_gh_auth
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "authenticated gh succeeds" 0
assert_has "authenticated gh keeps CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "authenticated gh never runs git-setup" 0 "$(line_count "$git_setup_calls")"

# ensure_gh_auth: unauthenticated in dry-run.
capture stage << 'EOF'
DRY_RUN=true
ensure_gh_auth
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "unauthenticated gh in dry-run succeeds" 0
assert_has "unauthenticated gh in dry-run counts one change" "$captured_stdout" "CHANGES=1"
assert_eq "unauthenticated gh in dry-run never runs git-setup" 0 "$(line_count "$git_setup_calls")"

# ensure_gh_auth: missing git-setup binary aborts.
capture stage BOOTSTRAP_GIT_SETUP_BIN="$SANDBOX/missing/git-setup" << 'EOF'
ensure_gh_auth
EOF
assert_status "missing git-setup binary aborts" 1
assert_stderr_has "missing git-setup binary is reported" "No se encontró $SANDBOX/missing/git-setup"

# ensure_gh_auth: unauthenticated without TTY aborts.
capture stage BOOTSTRAP_TTY="$SANDBOX/no-such-tty" << 'EOF'
ensure_gh_auth < /dev/null
EOF
assert_status "unauthenticated gh without TTY aborts" 1
assert_stderr_has "missing TTY is reported" "no hay TTY para lanzar"
assert_eq "missing TTY never runs git-setup" 0 "$(line_count "$git_setup_calls")"

pty_runner="$SANDBOX/pty-runner.py"
cat > "$pty_runner" << 'EOF'
import os
import subprocess
import sys

master, slave = os.openpty()
try:
    env = os.environ.copy()
    env["BOOTSTRAP_TTY"] = os.ttyname(slave)
    with open(sys.argv[2], "rb") as handle:
        code = handle.read().decode()
    bootstrap = 'HAKU_ROOT="$1" source "$1/runtime/lib/load.sh"\n' + code
    proc = subprocess.Popen(
        ["bash", "-Eeuo", "pipefail", "-c", bootstrap, "--", sys.argv[1]],
        stdin=slave,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        env=env,
    )
    out, err = proc.communicate()
    sys.stdout.buffer.write(out)
    sys.stderr.buffer.write(err)
    sys.exit(proc.returncode)
finally:
    os.close(slave)
    os.close(master)
EOF

# Helper: runs a runtime scenario with stdin attached to a real PTY and
# BOOTSTRAP_TTY pointing to its slave device, while stdout and stderr are
# pipes (simulating `make install | tee log`, where `-t 1` is false).
run_with_piped_stdout_and_pty() {
  local script_file="$SANDBOX/pty-scenario.sh"
  cat > "$script_file"
  reset_calls
  capture env \
    PATH="$stub_dir:$install_bin:$base_path" \
    STUB_PACMAN_CALLS="$pacman_calls" \
    STUB_GIT_CALLS="$git_calls" \
    STUB_MAKEPKG_CALLS="$makepkg_calls" \
    STUB_SUDO_CALLS="$sudo_calls" \
    STUB_GIT_SETUP_CALLS="$git_setup_calls" \
    STUB_GH_CALLS="$gh_calls" \
    STUB_LAST_BUILD_DIR="$last_build_dir" \
    STUB_GH_AUTH_FILE="$SANDBOX/gh-authenticated" \
    BOOTSTRAP_GH_BIN="$stub_dir/gh" \
    BOOTSTRAP_GIT_SETUP_BIN="$stub_dir/git-setup" \
    "$@" \
    python3 "$pty_runner" "$HAKU_ROOT" "$script_file"
}

if command -v python3 > /dev/null 2>&1; then
  # Interactive auth succeeds even when stdout is piped (not a TTY).
  run_with_piped_stdout_and_pty STUB_GIT_SETUP_AUTH_ON_SUCCESS=1 << 'EOF'
if [[ -t 1 ]]; then
  printf 'unexpected tty on stdout\n' >&2
  exit 99
fi
ensure_gh_auth
printf 'CHANGES=%s\n' "$CHANGES"
EOF
  assert_status "gh auth succeeds with controlling TTY and piped stdout" 0
  assert_has "gh auth increments CHANGES" "$captured_stdout" "CHANGES=1"
  assert_eq "git-setup setup runs once" 1 "$(line_count "$git_setup_calls")"
  assert_eq "git-setup receives setup subcommand" "setup" "$(< "$git_setup_calls")"
  assert_exists "gh auth run 1 persists authenticated state" "$SANDBOX/gh-authenticated"

  # Stateful run 2: keep the auth state created by run 1 and clear only call logs.
  auth_mtime_before="$(stat -c %Y.%N "$SANDBOX/gh-authenticated")"
  rm -f -- "$git_setup_calls" "$gh_calls"
  capture with_runtime \
    PATH="$stub_dir:$install_bin:$base_path" \
    STUB_GIT_SETUP_CALLS="$git_setup_calls" \
    STUB_GH_CALLS="$gh_calls" \
    STUB_GH_AUTH_FILE="$SANDBOX/gh-authenticated" \
    BOOTSTRAP_GH_BIN="$stub_dir/gh" \
    BOOTSTRAP_GIT_SETUP_BIN="$stub_dir/git-setup" << 'EOF'
ensure_gh_auth
printf 'CHANGES=%s\n' "$CHANGES"
EOF
  assert_status "gh auth run 2 succeeds with persisted state" 0
  assert_changes "gh auth run 2 keeps CHANGES at 0" 0
  assert_eq "gh auth run 2 makes zero git-setup calls" 0 "$(count_lines "$git_setup_calls")"
  assert_eq "gh auth run 2 leaves auth state unchanged" "$auth_mtime_before" "$(stat -c %Y.%N "$SANDBOX/gh-authenticated")"

  # Fallback to interactive menu when `git-setup setup` fails.
  run_with_piped_stdout_and_pty \
    STUB_GIT_SETUP_SUBCMD_FAILS=1 \
    STUB_GIT_SETUP_AUTH_ON_SUCCESS=1 << 'EOF'
ensure_gh_auth
printf 'CHANGES=%s\n' "$CHANGES"
EOF
  assert_status "gh auth falls back to interactive git-setup menu" 0
  assert_eq "git-setup runs setup then interactive fallback" 2 "$(line_count "$git_setup_calls")"
  assert_eq "first git-setup call uses setup" "setup" "$(head -n 1 "$git_setup_calls")"
  assert_eq "second git-setup call has no subcommand" "" "$(tail -n 1 "$git_setup_calls")"

  # Both subcommand and fallback fail.
  run_with_piped_stdout_and_pty \
    STUB_GIT_SETUP_SUBCMD_FAILS=1 \
    STUB_GIT_SETUP_MENU_FAILS=1 << 'EOF'
ensure_gh_auth
EOF
  assert_status "failing git-setup setup and fallback aborts" 1
  assert_stderr_has "failing git-setup is reported" "terminó con error"

  # git-setup exits 0, but gh auth status still fails.
  run_with_piped_stdout_and_pty << 'EOF'
ensure_gh_auth
EOF
  assert_status "still unauthenticated gh after git-setup aborts" 1
  assert_stderr_has "still unauthenticated gh is reported" "sigue sin autenticarse"
else
  skip "PTY-based gh auth scenarios" "python3 is not installed"
fi

# Chezmoi entry: runs from a temporary copy, requires CHEZMOI_SOURCE_DIR,
# and hashes bootstrap.yaml when rendered with chezmoi.
entry="$HAKU_ROOT/dotfiles/.chezmoiscripts/00-auth/run_onchange_before_02-bootstrap.sh.tmpl"
cp -- "$entry" "$SANDBOX/chezmoi-bootstrap"
reset_calls
printf '%s\n' '#!/usr/bin/env bash' 'exit 0' > "$install_bin/fake-wt"
printf '%s\n' '#!/usr/bin/env bash' 'exit 0' > "$install_bin/fake-git-setup"
chmod +x "$install_bin/fake-wt" "$install_bin/fake-git-setup"
printf 'authenticated\n' > "$SANDBOX/gh-authenticated"

reset_state
mkdir -p -- "$state_dir"
printf '%s\n' "aaaa1111bbbb2222cccc3333dddd4444eeee5555" > "$state_dir/pkg-a.sha"
printf '%s\n' "aaaa1111bbbb2222cccc3333dddd4444eeee5555" > "$state_dir/pkg-b.sha"

capture env \
  PATH="$stub_dir:$install_bin:$base_path" \
  PACKAGING_STATE_DIR="$state_dir" \
  STUB_PACMAN_DB="$pacman_db" \
  STUB_PACMAN_CALLS="$pacman_calls" \
  STUB_GIT_CALLS="$git_calls" \
  STUB_GH_CALLS="$gh_calls" \
  STUB_GH_AUTH_FILE="$SANDBOX/gh-authenticated" \
  BOOTSTRAP_GH_BIN="$stub_dir/gh" \
  BOOTSTRAP_GIT_SETUP_BIN="$stub_dir/git-setup" \
  HAKU_DATA_DIR="$custom_tools_dir" \
  CHEZMOI_SOURCE_DIR="$HAKU_ROOT/dotfiles" \
  bash "$SANDBOX/chezmoi-bootstrap" < /dev/null
assert_status "the chezmoi entry runs from a temporary copy without a TTY when converged" 0
assert_has "the chezmoi entry reports authenticated gh" "$captured_stdout" "ya GitHub CLI está autenticado"

capture env -u CHEZMOI_SOURCE_DIR bash "$SANDBOX/chezmoi-bootstrap" < /dev/null
assert_status "the chezmoi entry outside chezmoi exits 1" 1
assert_stderr_has "the chezmoi entry asks for chezmoi apply" "run this entry through chezmoi apply"

rendered="$(chezmoi --source "$HAKU_ROOT" --config "$SANDBOX/no-chezmoi.toml" execute-template < "$entry")"
settings_hash="$(sha256sum "$HAKU_ROOT/dotfiles/.chezmoidata/bootstrap.yaml")"
assert_has "the rendered entry carries the hash of bootstrap.yaml" "$rendered" "bootstrap.yaml hash: ${settings_hash%% *}"
