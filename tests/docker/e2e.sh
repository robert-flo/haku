#!/usr/bin/env bash
# End-to-end checks for the haku chezmoi source, run inside the Docker
# sandbox image built by the repository Dockerfile. Deterministic part only:
# every .tmpl entry renders, the managed files apply into a clean $HOME, the
# runtime base loads through its chezmoi entry, and the repository test
# suite passes in the clean environment.
#
# The system-mutating stages (duos, sudoers, bootstrap, forkhub, stack) are
# exercised by hand inside `make docker-run`, where gh auth and AUR builds
# can proceed under human control.
#
# Invoked by `make docker-test` as the unprivileged tester user.

set -Eeuo pipefail

HAKU_ROOT="${HAKU_ROOT:-/opt/haku}"
readonly HAKU_ROOT
# The canonical chezmoi source is the repository root: .chezmoiroot redirects
# it to dotfiles/. That is the resolved source chezmoi reports to entries as
# CHEZMOI_SOURCE_DIR.
readonly SOURCE_DIR="$HAKU_ROOT"
readonly DOTFILES_DIR="$HAKU_ROOT/dotfiles"
readonly CHEZMOI_CONFIG="$HOME/.config/chezmoi/haku.toml"
readonly CHEZMOI_STATE="$HOME/.config/chezmoi/haku-state.boltdb"

pass() {
  printf '  ✓ %s\n' "$1"
}

fail() {
  printf '  ✗ %s\n' "$1" >&2
  exit 1
}

# haku_chezmoi mirrors the source/config/state pinning of scripts/install.sh,
# so the sandbox never reads a personal chezmoi.toml or chezmoistate.boltdb.
haku_chezmoi() {
  chezmoi \
    --source "$SOURCE_DIR" \
    --config "$CHEZMOI_CONFIG" \
    --persistent-state "$CHEZMOI_STATE" \
    "$@"
}

check_templates_render() {
  local entry=""
  local -a entries=()

  mapfile -t entries < <(find "$DOTFILES_DIR/.chezmoiscripts" -type f -name '*.tmpl' | sort)
  if ((${#entries[@]} == 0)); then
    fail "no .tmpl entries found under $DOTFILES_DIR/.chezmoiscripts"
  fi
  for entry in "${entries[@]}"; do
    if ! haku_chezmoi execute-template < "$entry" > /dev/null; then
      fail "template does not render: ${entry#"$DOTFILES_DIR/"}"
    fi
  done
  pass "chezmoi renders every .tmpl entry (${#entries[@]})"
}

check_files_apply() {
  local managed=""
  local pending=""

  mkdir -p -- "${CHEZMOI_CONFIG%/*}"
  if ! haku_chezmoi apply --force --exclude scripts; then
    fail "chezmoi apply --exclude scripts failed"
  fi
  managed="$(haku_chezmoi managed --include dirs | LC_ALL=C sort)"
  [[ -n $managed ]] || fail "chezmoi manages no entries"
  if ! grep -qx '.config' <<< "$managed"; then
    fail "chezmoi does not manage .config"
  fi
  if ! grep -qx '.local/bin' <<< "$managed"; then
    fail "chezmoi does not manage .local/bin"
  fi
  [[ -d $HOME/.config ]] || fail "$HOME/.config was not created"
  [[ -d $HOME/.local/bin ]] || fail "$HOME/.local/bin was not created"
  pending="$(haku_chezmoi status --exclude scripts)" ||
    fail "chezmoi status --exclude scripts failed"
  if [[ -z $pending ]]; then
    pass "chezmoi apply lands the managed tree and leaves no pending diff"
  else
    fail "chezmoi status still reports pending changes"
  fi
}

check_runtime_loads() {
  if ! CHEZMOI_SOURCE_DIR="$DOTFILES_DIR" \
    bash "$DOTFILES_DIR/.chezmoiscripts/00-runtime/run_before_00-load-runtime.sh"; then
    fail "the runtime base does not load through its chezmoi entry"
  fi
  pass "the runtime base loads through its chezmoi entry"
}

check_packs_multiuser() {
  local tmp_base="" u="" uhome="" ustate="" status_out=""
  tmp_base="$(mktemp -d)"

  for u in niri-upstream hypr-upstream nyxuri omarchy alexsh; do
    uhome="$tmp_base/$u"
    ustate="$uhome/.local/state/haku/packs"
    mkdir -p "$uhome"
    if ! HOME="$uhome" HAKU_PACKS_STATE_DIR="$ustate" DRY_RUN=false CHANGES=0 \
      bash -c 'HAKU_ROOT="$1"; source "$1/runtime/lib/load.sh"; packs_apply_user "$2"' _ "$HAKU_ROOT" "$u"; then
      rm -rf "$tmp_base"
      fail "packs_apply_user failed for $u in container"
    fi
    status_out="$(HOME="$uhome" HAKU_PACKS_STATE_DIR="$ustate" \
      bash -c 'HAKU_ROOT="$1"; source "$1/runtime/lib/load.sh"; packs_status "$2"' _ "$HAKU_ROOT" "$u")" || {
        rm -rf "$tmp_base"
        fail "packs_status failed for $u in container"
      }
    if [[ -n $status_out ]]; then
      rm -rf "$tmp_base"
      fail "packs_status reported drift after apply for $u: $status_out"
    fi
  done

  for u in niri-classic niri; do
    uhome="$tmp_base/$u"
    ustate="$uhome/.local/state/haku/packs"
    mkdir -p "$uhome"
    if ! HOME="$uhome" HAKU_PACKS_STATE_DIR="$ustate" HAKU_PACKS_EXCLUDE_SCRIPTS=true DRY_RUN=false CHANGES=0 \
      bash -c 'HAKU_ROOT="$1"; source "$1/runtime/lib/load.sh"; packs_apply_user "$2"' _ "$HAKU_ROOT" "$u"; then
      rm -rf "$tmp_base"
      fail "packs_apply_user (files/templates) failed for $u in container"
    fi
    status_out="$(HOME="$uhome" HAKU_PACKS_STATE_DIR="$ustate" HAKU_PACKS_EXCLUDE_SCRIPTS=true \
      bash -c 'HAKU_ROOT="$1"; source "$1/runtime/lib/load.sh"; packs_status "$2"' _ "$HAKU_ROOT" "$u")" || {
        rm -rf "$tmp_base"
        fail "packs_status (files/templates) failed for $u in container"
      }
    if [[ -n $status_out ]]; then
      rm -rf "$tmp_base"
      fail "packs_status reported drift after apply for $u: $status_out"
    fi
  done

  if [[ ! -f "$tmp_base/niri/.config/environment.d/90-kaku-board.conf" ]]; then
    rm -rf "$tmp_base"
    fail "niri missing 40-owner 90-kaku-board.conf after packs_apply_user"
  fi
  if [[ ! -f "$tmp_base/niri/.config/noctalia/tools/orbit-items.toml" ]]; then
    rm -rf "$tmp_base"
    fail "niri missing wm-niri-personal orbit-items.toml after packs_apply_user"
  fi
  if [[ -e "$tmp_base/niri-classic/.config/environment.d/90-kaku-board.conf" ]]; then
    rm -rf "$tmp_base"
    fail "niri-classic leaked 90-kaku-board.conf"
  fi
  if grep -rnq "OPENBOARD_STORE" "$tmp_base/niri-classic/.zshenv" "$tmp_base/niri-classic/.config/zsh" "$tmp_base/niri-classic/.config/fish" 2> /dev/null; then
    rm -rf "$tmp_base"
    fail "niri-classic leaked OPENBOARD_STORE into shell configs"
  fi

  rm -rf "$tmp_base"
  pass "multi-user packs_apply_user converges cleanly with zero drift (niri-upstream, hypr-upstream, nyxuri, omarchy, alexsh, niri-classic, niri)"
}

check_repo_tests() {
  if ! bash "$HAKU_ROOT/tests/run.sh"; then
    fail "the repository test suite failed inside the sandbox"
  fi
  pass "the repository test suite passes inside the sandbox"
}

check_install_identity() (
  sudo -n useradd --create-home niri-upstream
  chmod o-rwx -- "$HAKU_ROOT"
  trap 'chmod o+rx -- "$HAKU_ROOT"; sudo -n userdel -r niri-upstream' EXIT
  local before="" seed_before="" config=/home/niri-upstream/.config/niri/config.kdl
  local seed=/var/lib/workstation-converge/home-seeds/niri-upstream.tar
  apply_as_headless_profile() {
    # shellcheck disable=SC2016 # executed by Bash with its own runtime
    env XDG_RUNTIME_DIR=/not-the-target DBUS_SESSION_BUS_ADDRESS=unix:path=/not-the-target/bus \
      HAKU_ROOT="$HAKU_ROOT" CHEZMOI_BIN="$(command -v chezmoi)" bash -c '
        source "$HAKU_ROOT/runtime/lib/load.sh"
        source "$HAKU_ROOT/runtime/lib/install-profiles.sh"
        install_user_profile niri-upstream
      '
  }
  apply_as_headless_profile
  [[ $(sudo -n stat -c %U "$config") == "niri-upstream" ]]
  before="$(sudo -n stat -c '%y %z' "$config")"
  [[ $(stat -c '%u:%g:%a' "$seed") == "0:0:644" ]]
  tar -xOf "$seed" ./.config/niri/config.kdl | sudo -n cmp - "$config"
  seed_before="$(stat -c '%y %z' "$seed")"
  apply_as_headless_profile
  [[ $(sudo -n stat -c '%y %z' "$config") == "$before" ]]
  [[ $(stat -c '%y %z' "$seed") == "$seed_before" ]]
  pass "install applies packs twice as a headless local user without access to the checkout"
)

main() {
  printf '\n▸ haku dotfiles end-to-end checks (container)\n\n'
  check_templates_render
  check_files_apply
  check_runtime_loads
  check_packs_multiuser
  check_install_identity
  check_repo_tests
  printf '\n✓ all end-to-end checks passed\n'
}

main "$@"
