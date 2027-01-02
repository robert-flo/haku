#!/usr/bin/env bash
# End-to-end checks for the 100% pure declarative haku dotfiles source and
# multi-user convergence inside the Docker sandbox image.

set -Eeuo pipefail

HAKU_ROOT="${HAKU_ROOT:-/opt/haku}"
readonly HAKU_ROOT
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

haku_chezmoi() {
  chezmoi \
    --source "$SOURCE_DIR" \
    --config "$CHEZMOI_CONFIG" \
    --persistent-state "$CHEZMOI_STATE" \
    "$@"
}

check_pure_dotfiles_guard() {
  local forbidden=""
  forbidden="$(find "$DOTFILES_DIR" \( -name 'run_*' -o -name '.chezmoiscripts*' \))"
  if [[ -n $forbidden ]]; then
    fail "imperative hooks found under $DOTFILES_DIR: $forbidden"
  fi
  pass "dotfiles/ is 100% pure declarative (0 run_* hooks and 0 .chezmoiscripts)"
}

check_files_apply() {
  local managed=""
  local pending=""

  mkdir -p -- "${CHEZMOI_CONFIG%/*}"
  if ! haku_chezmoi apply --force; then
    fail "chezmoi apply failed"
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
  pending="$(haku_chezmoi status)" ||
    fail "chezmoi status failed"
  if [[ -z $pending ]]; then
    pass "chezmoi apply lands the managed tree and leaves no pending diff"
  else
    fail "chezmoi status still reports pending changes"
  fi
}

check_runtime_loads() {
  if ! bash -c 'HAKU_ROOT="$1"; source "$1/runtime/lib/load.sh"' _ "$HAKU_ROOT"; then
    fail "the runtime base does not load cleanly"
  fi
  pass "the runtime base loads cleanly"
}

check_packs_multiuser() {
  local tmp_base="" u="" uhome="" ustate="" status_out=""
  tmp_base="$(mktemp -d)"

  for u in niri-upstream hypr-upstream nyxuri omarchy alexsh niri-classic niri; do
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
  pass "multi-user pure packs_apply_user converges cleanly with zero drift across all 7 profiles"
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
  check_pure_dotfiles_guard
  check_files_apply
  check_runtime_loads
  check_packs_multiuser
  check_install_identity
  check_repo_tests
  printf '\n✓ all end-to-end checks passed\n'
}

main "$@"
