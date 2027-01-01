#!/usr/bin/env bash
# Duo packages: haku queries the remote packaging commit with `git ls-remote`
# before cloning anything, tracks the last built/verified SHA under
# PACKAGING_STATE_DIR, and clones/builds with makepkg only when a package is
# missing or the remote SHA changed. Stateful stubs stand in for git, pacman,
# vercmp, and makepkg so the case never builds or installs real packages.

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
  local count=""
  count="$(wc -l < "$1")"
  printf '%s\n' "$((count))"
}

clone_count() {
  local count=0
  if [[ -f $1 ]]; then
    count="$(grep -c '^clone ' "$1" || true)"
  fi
  printf '%s\n' "$count"
}

ls_remote_count() {
  local count=0
  if [[ -f $1 ]]; then
    count="$(grep -c '^ls-remote ' "$1" || true)"
  fi
  printf '%s\n' "$count"
}

stub_dir="$SANDBOX/stub-bin"
state_dir="$SANDBOX/packaging-state"
pacman_db="$SANDBOX/pacman.db"
calls="$SANDBOX/makepkg.calls"
git_calls="$SANDBOX/git.calls"
mkdir -p -- "$stub_dir" "$pacman_db"

# git stub handles both ls-remote and clone.
cat > "$stub_dir/git" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_GIT_CALLS"
if [[ ${1:-} == "ls-remote" ]]; then
  [[ -z ${STUB_LS_REMOTE_FAILS:-} ]] || exit 128
  printf '%s\t%s\n' "${STUB_REMOTE_SHA:-aaaa1111bbbb2222cccc3333dddd4444eeee5555}" "${!#}"
  exit 0
fi
[[ -z ${STUB_CLONE_FAILS:-} ]] || exit 128
destination="${!#}"
mkdir -p -- "$destination"
pkg_name="${destination##*/}"
printf 'pkgname=%s\npkgver=%s\npkgrel=1\n' "$pkg_name" "${STUB_PKGVER:-0.2.0}" > "$destination/PKGBUILD"
EOF

# pacman -Q reads package versions from STUB_PACMAN_DB/<pkg>.
cat > "$stub_dir/pacman" << 'EOF'
#!/usr/bin/env bash
pkg="${2:-}"
if [[ -f "$STUB_PACMAN_DB/$pkg" ]]; then
  printf '%s %s\n' "$pkg" "$(< "$STUB_PACMAN_DB/$pkg")"
  exit 0
fi
exit 1
EOF

# vercmp prints -1, 0, or 1 like the pacman tool.
cat > "$stub_dir/vercmp" << 'EOF'
#!/usr/bin/env bash
if [[ $1 == "$2" ]]; then echo 0; elif [[ $(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n1) == "$1" ]]; then echo -1; else echo 1; fi
EOF

# makepkg records the call and mutates STUB_PACMAN_DB so subsequent runs see the
# installed version.
cat > "$stub_dir/makepkg" << 'EOF'
#!/usr/bin/env bash
printf '%s|%s\n' "$PWD" "$*" >> "$STUB_CALLS"
if [[ -f PKGBUILD ]]; then
  # shellcheck disable=SC1091
  source ./PKGBUILD
  printf '%s-%s\n' "$pkgver" "$pkgrel" > "$STUB_PACMAN_DB/$pkgname"
fi
EOF
chmod +x "$stub_dir"/*

reset_state() {
  rm -rf -- "$state_dir" "$pacman_db"
  mkdir -p -- "$pacman_db"
}

stage() {
  rm -f -- "$calls" "$git_calls"
  touch -- "$calls" "$git_calls"
  with_runtime \
    PATH="$stub_dir:$PATH" \
    PACKAGING_STATE_DIR="$state_dir" \
    STUB_PACMAN_DB="$pacman_db" \
    STUB_CALLS="$calls" \
    STUB_GIT_CALLS="$git_calls" \
    "$@"
}

# 1. Stateful Run 1 (missing package) -> clones, builds, records SHA.
reset_state
capture stage STUB_PKGVER=0.2.0 STUB_REMOTE_SHA=1111111111111111111111111111111111111111 << 'EOF'
install_duo_package workstation-converge https://example.invalid/workstation-converge.git HEAD
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "run 1: a missing package is installed" 0
assert_has "run 1: counts one change" "$captured_stdout" "CHANGES=1"
assert_eq "run 1: ls-remote runs once" 1 "$(ls_remote_count "$git_calls")"
assert_eq "run 1: git clone runs once" 1 "$(clone_count "$git_calls")"
assert_eq "run 1: makepkg runs once" 1 "$(line_count "$calls")"
assert_has "run 1: makepkg syncs deps and installs" "$(< "$calls")" "--syncdeps --install --needed --noconfirm"
assert_has "run 1: makepkg runs in the cloned packaging repository" "$(< "$calls")" "/workstation-converge|"
assert_eq "run 1: recorded SHA is stored" "1111111111111111111111111111111111111111" "$(< "$state_dir/workstation-converge.sha")"
assert_eq "run 1: pacman DB records installed version" "0.2.0-1" "$(< "$pacman_db/workstation-converge")"

# 2. Stateful Run 2 (same remote SHA) -> CHANGES=0, 0 clone, 0 makepkg, state unchanged.
state_mtime_before="$(stat -c %Y.%N "$state_dir/workstation-converge.sha")"
capture stage STUB_PKGVER=0.2.0 STUB_REMOTE_SHA=1111111111111111111111111111111111111111 << 'EOF'
install_duo_package workstation-converge https://example.invalid/workstation-converge.git HEAD
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "run 2: unchanged remote SHA succeeds" 0
assert_has "run 2: keeps CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "run 2: ls-remote runs once" 1 "$(ls_remote_count "$git_calls")"
assert_eq "run 2: zero git clones" 0 "$(clone_count "$git_calls")"
assert_eq "run 2: zero makepkg calls" 0 "$(line_count "$calls")"
assert_eq "run 2: state file unchanged" "$state_mtime_before" "$(stat -c %Y.%N "$state_dir/workstation-converge.sha")"

# 3. Remote SHA changes, PKGBUILD version unchanged -> clones, skips build, updates SHA.
capture stage STUB_PKGVER=0.2.0 STUB_REMOTE_SHA=2222222222222222222222222222222222222222 << 'EOF'
install_duo_package workstation-converge https://example.invalid/workstation-converge.git HEAD
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "new SHA with same PKGBUILD succeeds" 0
assert_has "new SHA with same PKGBUILD keeps CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "new SHA with same PKGBUILD clones once" 1 "$(clone_count "$git_calls")"
assert_eq "new SHA with same PKGBUILD does not build" 0 "$(line_count "$calls")"
assert_eq "new SHA with same PKGBUILD records new SHA" "2222222222222222222222222222222222222222" "$(< "$state_dir/workstation-converge.sha")"

# 4. Remote SHA changes, PKGBUILD version is newer -> clones, builds, updates SHA.
capture stage STUB_PKGVER=0.3.0 STUB_REMOTE_SHA=3333333333333333333333333333333333333333 << 'EOF'
install_duo_package workstation-converge https://example.invalid/workstation-converge.git HEAD
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "new SHA with newer PKGBUILD succeeds" 0
assert_has "new SHA with newer PKGBUILD counts one change" "$captured_stdout" "CHANGES=1"
assert_eq "new SHA with newer PKGBUILD clones once" 1 "$(clone_count "$git_calls")"
assert_eq "new SHA with newer PKGBUILD builds once" 1 "$(line_count "$calls")"
assert_eq "new SHA with newer PKGBUILD records new SHA" "3333333333333333333333333333333333333333" "$(< "$state_dir/workstation-converge.sha")"
assert_eq "new SHA with newer PKGBUILD updates installed version" "0.3.0-1" "$(< "$pacman_db/workstation-converge")"

# 5. Dry-run when remote SHA differs -> ls-remote only, 0 clone, 0 state write.
capture stage STUB_PKGVER=0.4.0 STUB_REMOTE_SHA=4444444444444444444444444444444444444444 << 'EOF'
DRY_RUN=true
install_duo_package workstation-converge https://example.invalid/workstation-converge.git HEAD
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "dry-run with new SHA succeeds" 0
assert_has "dry-run with new SHA counts one change" "$captured_stdout" "CHANGES=1"
assert_has "dry-run with new SHA prints [CAMBIO]" "$captured_stdout" "[CAMBIO]"
assert_eq "dry-run with new SHA runs ls-remote once" 1 "$(ls_remote_count "$git_calls")"
assert_eq "dry-run with new SHA does not clone" 0 "$(clone_count "$git_calls")"
assert_eq "dry-run with new SHA does not build" 0 "$(line_count "$calls")"
assert_eq "dry-run with new SHA leaves state untouched" "3333333333333333333333333333333333333333" "$(< "$state_dir/workstation-converge.sha")"

# 6. ls-remote fails while package is installed -> [WARN], CHANGES=0, continues.
capture stage STUB_LS_REMOTE_FAILS=1 << 'EOF'
install_duo_package workstation-converge https://example.invalid/workstation-converge.git HEAD
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "ls-remote failure with installed package succeeds" 0
assert_has "ls-remote failure with installed package keeps CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_stderr_has "ls-remote failure with installed package warns visibly" "[WARN]"
assert_eq "ls-remote failure with installed package does not clone" 0 "$(clone_count "$git_calls")"
assert_eq "ls-remote failure with installed package does not build" 0 "$(line_count "$calls")"

# 7. ls-remote fails while package is missing -> error and abort.
reset_state
capture stage STUB_LS_REMOTE_FAILS=1 << 'EOF'
install_duo_package rf-stack-update https://example.invalid/rf-stack-update.git HEAD
EOF
assert_status "ls-remote failure with missing package aborts" 1
assert_stderr_has "ls-remote failure with missing package names the package" "No se pudo consultar el remoto de rf-stack-update"
assert_eq "ls-remote failure with missing package does not clone" 0 "$(clone_count "$git_calls")"
assert_eq "ls-remote failure with missing package does not build" 0 "$(line_count "$calls")"

# 8. Dry-run when package is missing -> ls-remote only, 0 clone, 0 state dir created.
reset_state
capture stage STUB_PKGVER=0.2.0 STUB_REMOTE_SHA=5555555555555555555555555555555555555555 << 'EOF'
DRY_RUN=true
install_duo_package rf-stack-update https://example.invalid/rf-stack-update.git HEAD
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "dry-run with missing package succeeds" 0
assert_has "dry-run with missing package counts one change" "$captured_stdout" "CHANGES=1"
assert_eq "dry-run with missing package does not clone" 0 "$(clone_count "$git_calls")"
assert_eq "dry-run with missing package does not build" 0 "$(line_count "$calls")"
assert_missing "dry-run with missing package writes no state file" "$state_dir/rf-stack-update.sha"

# 9. Failed clone aborts.
reset_state
capture stage STUB_CLONE_FAILS=1 << 'EOF'
install_duo_package rf-stack-update https://example.invalid/rf-stack-update.git HEAD
EOF
assert_status "a failed clone aborts" 1
assert_stderr_has "the failed clone names the package" "No se pudo clonar el empaquetado de rf-stack-update"
assert_eq "a failed clone does not build" 0 "$(line_count "$calls")"

# 10. Invalid duos.yaml aborts on load.
sandbox_data bad-duos duos.yaml > "$SANDBOX/bad-duos.dir" << 'EOF'
duos:
  - name: broken-duo
EOF
bad_duos_dir="$(< "$SANDBOX/bad-duos.dir")"
capture stage HAKU_DATA_DIR="$bad_duos_dir" << 'EOF'
printf 'resumed\n'
EOF
assert_status "a duo entry without packaging repository aborts on load" 1
assert_stderr_has "the invalid duo catalog names the path" "duos"
assert_stderr_has "the invalid duo catalog names the file" "duos.yaml"

# 11. Custom duo catalog from sandbox_data.
reset_state
sandbox_data custom-duos duos.yaml > "$SANDBOX/custom-duos.dir" << 'EOF'
duos:
  - name: duo-one
    repo: https://example.invalid/duo-one.git
    ref: refs/heads/main
  - name: duo-two
    repo: https://example.invalid/duo-two.git
    ref: HEAD
EOF
custom_duos_dir="$(< "$SANDBOX/custom-duos.dir")"
capture stage HAKU_DATA_DIR="$custom_duos_dir" STUB_PKGVER=0.2.0 << 'EOF'
install_duo_packages
EOF
assert_status "custom duo catalog from sandbox_data is installed" 0
assert_eq "each custom duo package is built once" 2 "$(line_count "$calls")"
assert_has "first custom duo queries its configured ref" "$(< "$git_calls")" "ls-remote -- https://example.invalid/duo-one.git refs/heads/main"
assert_has "first custom duo clones its configured ref with --branch" "$(< "$git_calls")" "--branch main https://example.invalid/duo-one.git"
assert_has "second custom duo queries its configured ref" "$(< "$git_calls")" "ls-remote -- https://example.invalid/duo-two.git HEAD"

# 12. Full duos.yaml run 1 + run 2 idempotency.
reset_state
capture stage STUB_PKGVER=0.2.0 STUB_REMOTE_SHA=6666666666666666666666666666666666666666 << 'EOF'
install_duo_packages
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "every duo package from duos.yaml is installed" 0
assert_eq "each duo package is built once" 11 "$(line_count "$calls")"
assert_has "full run 1 counts 11 changes" "$captured_stdout" "CHANGES=11"

capture stage STUB_PKGVER=0.2.0 STUB_REMOTE_SHA=6666666666666666666666666666666666666666 << 'EOF'
install_duo_packages
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "second run of duos.yaml succeeds" 0
assert_has "second run of duos.yaml keeps CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "second run of duos.yaml runs 11 ls-remote calls" 11 "$(ls_remote_count "$git_calls")"
assert_eq "second run of duos.yaml does zero git clones" 0 "$(clone_count "$git_calls")"
assert_eq "second run of duos.yaml does zero builds" 0 "$(line_count "$calls")"
