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

# Build a clean PATH without $SANDBOX/duo-bin so bootstrap scenarios control
# exactly which tool binaries exist.
base_path="${PATH//:$SANDBOX\/duo-bin/}"
base_path="${base_path//$SANDBOX\/duo-bin:/}"

stub_dir="$SANDBOX/bootstrap-stubs"
install_bin="$SANDBOX/installed-bin"
calls_dir="$SANDBOX/calls"
mkdir -p -- "$stub_dir" "$install_bin" "$calls_dir"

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
  for missing in ${STUB_MISSING_PREREQS:-}; do
    if [[ $pkg == "$missing" ]]; then
      exit 1
    fi
  done
  printf '%s 1.0-1\n' "$pkg"
  exit 0
fi
if [[ -n ${STUB_PACMAN_FAILS:-} ]]; then
  exit 1
fi
exit 0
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
if [[ -n ${STUB_GIT_FAILS:-} ]]; then
  exit 1
fi
dest="${@: -1}"
mkdir -p -- "$dest"
printf '%s\n' "$(dirname -- "$dest")" > "$STUB_LAST_BUILD_DIR"
printf '%s\n' 'pkgname=stub' 'pkgver=1.0.0' 'pkgrel=1' > "$dest/PKGBUILD"
EOF

cat > "$stub_dir/makepkg" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_MAKEPKG_CALLS"
if [[ -n ${STUB_MAKEPKG_FAILS:-} ]]; then
  exit 1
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
  "$stub_dir/sudo" \
  "$stub_dir/git" \
  "$stub_dir/makepkg" \
  "$stub_dir/gh" \
  "$stub_dir/git-setup"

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

# Idempotency: installed binary does nothing and keeps CHANGES at 0.
capture stage << 'EOF'
printf '%s\n' '#!/usr/bin/env bash' 'exit 0' > "$SANDBOX/installed-bin/fake-wt"
chmod +x "$SANDBOX/installed-bin/fake-wt"
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt"
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "already installed bootstrap tool succeeds" 0
assert_has "already installed bootstrap tool keeps CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "already installed bootstrap tool never calls pacman" 0 "$(line_count "$pacman_calls")"
assert_eq "already installed bootstrap tool never calls git" 0 "$(line_count "$git_calls")"
assert_eq "already installed bootstrap tool never calls makepkg" 0 "$(line_count "$makepkg_calls")"

# Dry-run: missing binary counts a change without cloning or building.
capture stage << 'EOF'
DRY_RUN=true
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt"
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "missing bootstrap tool in dry-run succeeds" 0
assert_has "missing bootstrap tool in dry-run counts one change" "$captured_stdout" "CHANGES=1"
assert_eq "dry-run never calls pacman" 0 "$(line_count "$pacman_calls")"
assert_eq "dry-run never calls git" 0 "$(line_count "$git_calls")"
assert_eq "dry-run never calls makepkg" 0 "$(line_count "$makepkg_calls")"

# Real run: missing prereq installed, clone + makepkg run via as_invoker, temp dir cleaned up.
capture stage \
  STUB_MISSING_PREREQS="base-devel" \
  STUB_INSTALL_BINARY="$install_bin/fake-wt" << 'EOF'
as_invoker_log="$SANDBOX/as-invoker.calls"
as_invoker() {
  printf '%s\n' "$*" >> "$as_invoker_log"
  env "$@"
}
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt"
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "missing bootstrap tool installs cleanly" 0
assert_has "installing a bootstrap tool increments CHANGES" "$captured_stdout" "CHANGES=1"
assert_has "only missing prereq package is passed to pacman -S" "$(< "$pacman_calls")" "-S --needed --noconfirm base-devel"
assert_eq "git clone runs once" 1 "$(line_count "$git_calls")"
assert_eq "makepkg runs once" 1 "$(line_count "$makepkg_calls")"
assert_has "makepkg runs with syncdeps install needed noconfirm" "$(< "$makepkg_calls")" "--syncdeps --install --needed --noconfirm"
assert_has "makepkg runs through as_invoker (never as root)" "$(< "$SANDBOX/as-invoker.calls")" "makepkg --syncdeps --install --needed --noconfirm"
assert_has "git clone runs through as_invoker" "$(< "$SANDBOX/as-invoker.calls")" "git clone --quiet --depth 1"
assert_missing "temporary build directory is removed on exit" "$(< "$last_build_dir")"

# Real run when all prereqs exist: pacman -S is not called.
capture stage STUB_INSTALL_BINARY="$install_bin/fake-wt" << 'EOF'
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt"
EOF
assert_status "install with prereqs already present succeeds" 0
if grep -q -- '-S --needed' "$pacman_calls"; then
  fail "pacman -S must not run when all prereqs are already installed"
fi
pass "pacman -S is skipped when all prereqs are installed"

# Fail-fast: pacman, git clone, makepkg, or missing binary after install.
capture stage STUB_MISSING_PREREQS="git" STUB_PACMAN_FAILS=1 << 'EOF'
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt"
EOF
assert_status "failing pacman prereq install aborts" 1
assert_stderr_has "failing pacman prereq reports missing package" "No se pudieron instalar los prerrequisitos de bootstrap: git"
assert_eq "failing pacman never clones" 0 "$(line_count "$git_calls")"

capture stage STUB_GIT_FAILS=1 << 'EOF'
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt"
EOF
assert_status "failing git clone aborts" 1
assert_stderr_has "failing git clone reports repo URL" "No se pudo clonar el empaquetado de ravn-git-bare-clone"
assert_eq "failing git clone never runs makepkg" 0 "$(line_count "$makepkg_calls")"

capture stage STUB_MAKEPKG_FAILS=1 << 'EOF'
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt"
EOF
assert_status "failing makepkg aborts" 1
assert_stderr_has "failing makepkg is reported" "No se pudo construir e instalar ravn-git-bare-clone con makepkg"
assert_missing "build directory is cleaned up after makepkg failure" "$(< "$last_build_dir")"

capture stage << 'EOF'
ensure_bootstrap_tool "ravn-git-bare-clone" "https://example.invalid/wt.git" "fake-wt"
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
    - package: pkg-b
      repo: https://example.invalid/b.git
      binary: fake-git-setup
  gh_bin: gh
  git_setup_bin: git-setup
  git_setup_subcommand: setup
  tty_device: /dev/tty
EOF
custom_tools_dir="$(< "$SANDBOX/custom-bootstrap-tools.dir")"

capture stage HAKU_DATA_DIR="$custom_tools_dir" << 'EOF'
DRY_RUN=true
ensure_bootstrap_tools
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "ensure_bootstrap_tools iterates custom bootstrap.yaml tools" 0
assert_has "ensure_bootstrap_tools counts both missing tools" "$captured_stdout" "CHANGES=2"
assert_has "ensure_bootstrap_tools processes pkg-a" "$captured_stdout" "pkg-a"
assert_has "ensure_bootstrap_tools processes pkg-b" "$captured_stdout" "pkg-b"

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

capture env \
  PATH="$stub_dir:$install_bin:$base_path" \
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
