#!/usr/bin/env bash
# shellcheck disable=SC2016
# Notification daemon masks (mako, swaync, dunst) live exclusively in
# wm-niri-personal (symlinks in chezmoi + session-sync module) so omarchy,
# nyxuri, and vanilla profiles never receive them.

set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PACK_DIR="$REPO_ROOT/dotfiles/packs/wm-niri-personal"
MODULE_SCRIPT="$REPO_ROOT/session-sync/modules/wm-niri-personal/notification-daemon-mask.sh"

PASS_COUNT=0
FAIL_COUNT=0
pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  printf '  [PASS] %s\n' "$1"
}
fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  printf '  [FAIL] %s\n' "$1" >&2
}
check() {
  local d="$1"
  shift
  if "$@" > /dev/null; then pass "$d"; else fail "$d"; fi
}

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

export HAKU_ROOT="$REPO_ROOT"
export RF_TMP_ROOT="$WORK/tmp"
mkdir -p "$RF_TMP_ROOT"
# shellcheck source=runtime/lib/load.sh
# shellcheck disable=SC1091
source "$REPO_ROOT/runtime/lib/load.sh"

check "módulo notification-daemon-mask.sh existe y es ejecutable" test -x "$MODULE_SCRIPT"
check "hook legado en wm-niri-personal fue retirado" \
  test ! -e "$PACK_DIR/run_onchange_after_mask-notification-daemons.sh.tmpl"
check "el módulo no lleva rutas /home/<user> hardcodeadas" \
  bash -c 'test -z "$(grep -F "/home/" "$1" || true)"' _ "$MODULE_SCRIPT"
check "el módulo pasa bash -n" bash -n "$MODULE_SCRIPT"
if command -v shellcheck > /dev/null 2>&1; then
  check "el módulo pasa shellcheck" shellcheck "$MODULE_SCRIPT"
fi
check "el módulo detiene mako, swaync y dunst" \
  grep -q 'stop mako.service swaync.service dunst.service' "$MODULE_SCRIPT"

for unit in mako swaync dunst; do
  target="$PACK_DIR/dot_config/systemd/user/symlink_${unit}.service"
  check "máscara de ${unit} apunta a /dev/null" bash -c 'test "$(cat "$1")" = "/dev/null"' _ "$target"
done

user_excludes_pack() {
  ! grep -qx "wm-niri-personal" <<< "$(packs_list_for_user "$1")"
}

for u in omarchy nyxuri niri-upstream hypr-upstream alexsh; do
  check "$u no recibe wm-niri-personal" user_excludes_pack "$u"
done

printf '\n%d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
