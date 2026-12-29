#!/usr/bin/env bash
# Duo packages: haku clones the packaging repository named in duos.yaml and
# builds the package only when it is missing or older than the PKGBUILD. Stubs
# stand in for git, pacman, vercmp, and makepkg, so the case never builds or
# installs anything.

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

stub_dir="$SANDBOX/stub-bin"
calls="$SANDBOX/makepkg.calls"
git_calls="$SANDBOX/git.calls"
mkdir -- "$stub_dir"

# git clone writes a PKGBUILD with STUB_PKGVER into the destination, or fails
# when STUB_CLONE_FAILS is set.
cat > "$stub_dir/git" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_GIT_CALLS"
[[ -z ${STUB_CLONE_FAILS:-} ]] || exit 128
destination="${!#}"
mkdir -p -- "$destination"
printf 'pkgver=%s\npkgrel=1\n' "$STUB_PKGVER" > "$destination/PKGBUILD"
EOF
# pacman -Q answers with STUB_INSTALLED, or fails when it is empty.
cat > "$stub_dir/pacman" << 'EOF'
#!/usr/bin/env bash
[[ -n ${STUB_INSTALLED:-} ]] || exit 1
printf '%s %s\n' "$2" "$STUB_INSTALLED"
EOF
# vercmp prints -1, 0, or 1 like the pacman tool.
cat > "$stub_dir/vercmp" << 'EOF'
#!/usr/bin/env bash
if [[ $1 == "$2" ]]; then echo 0; elif [[ $(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n1) == "$1" ]]; then echo -1; else echo 1; fi
EOF
cat > "$stub_dir/makepkg" << 'EOF'
#!/usr/bin/env bash
printf '%s|%s\n' "$PWD" "$*" >> "$STUB_CALLS"
EOF
chmod +x "$stub_dir"/*

stage() {
  rm -f -- "$calls" "$git_calls"
  touch -- "$calls" "$git_calls"
  with_runtime PATH="$stub_dir:$PATH" STUB_CALLS="$calls" STUB_GIT_CALLS="$git_calls" STUB_PKGVER=0.2.0 "$@"
}

capture stage STUB_INSTALLED="" << 'EOF'
install_duo_package workstation-converge https://example.invalid/workstation-converge.git
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "a missing package is installed" 0
assert_has "a missing package counts one change" "$captured_stdout" "CHANGES=1"
assert_eq "a missing package is built once" 1 "$(line_count "$calls")"
assert_has "makepkg syncs deps and installs" "$(< "$calls")" "--syncdeps --install --needed --noconfirm"
assert_has "makepkg runs in the cloned packaging repository" "$(< "$calls")" "/workstation-converge|"

capture stage STUB_INSTALLED=0.2.0-1 << 'EOF'
install_duo_package workstation-converge https://example.invalid/workstation-converge.git
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "an up-to-date package succeeds" 0
assert_has "an up-to-date package keeps CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "an up-to-date package is not built" 0 "$(line_count "$calls")"

capture stage STUB_INSTALLED=0.1.0-1 << 'EOF'
install_duo_package rf-stack-update https://example.invalid/rf-stack-update.git
EOF
assert_status "an older package is upgraded" 0
assert_eq "an older package is built" 1 "$(line_count "$calls")"

capture stage STUB_INSTALLED="" << 'EOF'
DRY_RUN=true
install_duo_package rf-stack-update https://example.invalid/rf-stack-update.git
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "a dry run succeeds" 0
assert_has "a dry run counts the pending install" "$captured_stdout" "CHANGES=1"
assert_eq "a dry run does not build" 0 "$(line_count "$calls")"

capture stage STUB_CLONE_FAILS=1 << 'EOF'
install_duo_package rf-stack-update https://example.invalid/rf-stack-update.git
EOF
assert_status "a failed clone aborts" 1
assert_stderr_has "the failed clone names the package" "No se pudo clonar el empaquetado de rf-stack-update"
assert_eq "a failed clone does not build" 0 "$(line_count "$calls")"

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

sandbox_data custom-duos duos.yaml > "$SANDBOX/custom-duos.dir" << 'EOF'
duos:
  - name: duo-one
    repo: https://example.invalid/duo-one.git
  - name: duo-two
    repo: https://example.invalid/duo-two.git
EOF
custom_duos_dir="$(< "$SANDBOX/custom-duos.dir")"
capture stage HAKU_DATA_DIR="$custom_duos_dir" STUB_INSTALLED="" << 'EOF'
install_duo_packages
EOF
assert_status "custom duo catalog from sandbox_data is installed" 0
assert_eq "each custom duo package is built once" 2 "$(line_count "$calls")"
assert_has "first custom duo clones its configured repo" "$(< "$git_calls")" "https://example.invalid/duo-one.git"
assert_has "second custom duo clones its configured repo" "$(< "$git_calls")" "https://example.invalid/duo-two.git"

capture stage STUB_INSTALLED="" << 'EOF'
install_duo_packages
EOF
assert_status "every duo package from duos.yaml is installed" 0
assert_eq "each duo package is built once" 2 "$(line_count "$calls")"
