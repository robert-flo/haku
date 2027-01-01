#!/usr/bin/env bash
# shellcheck disable=SC2016
# Notification daemon masks (mako, swaync, dunst) live exclusively in
# wm-niri-personal so omarchy/nyxuri/vanilla profiles never receive them.

set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PACK_DIR="$REPO_ROOT/dotfiles/packs/wm-niri-personal"
SCRIPT="$PACK_DIR/run_onchange_after_mask-notification-daemons.sh.tmpl"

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

check "la plantilla existe" test -f "$SCRIPT"
check "la plantilla no lleva rutas /home/<user> hardcodeadas" bash -c 'test -z "$(grep -F "/home/" "$1" || true)"' _ "$SCRIPT"

for unit in mako swaync dunst; do
  target="$PACK_DIR/dot_config/systemd/user/symlink_${unit}.service"
  check "máscara de ${unit} apunta a /dev/null" bash -c 'test "$(cat "$1")" = "/dev/null"' _ "$target"
done

override="$WORK/override_niri.json"
packs_write_override_json niri "$override"
chezmoi --source "$PACK_DIR" --config "$WORK/c.toml" --persistent-state "$WORK/s.boltdb" \
  --override-data-file "$override" execute-template < "$SCRIPT" > "$WORK/script.sh"

check "render niri sin placeholders" bash -c 'test -z "$(grep -F "{{" "$1" || true)"' _ "$WORK/script.sh"
check "render niri pasa bash -n" bash -n "$WORK/script.sh"
check "render niri para los tres daemons" grep -q 'systemctl --user stop mako.service swaync.service dunst.service' "$WORK/script.sh"

user_excludes_pack() {
  ! grep -qx "wm-niri-personal" <<< "$(packs_list_for_user "$1")"
}

for u in omarchy nyxuri niri-upstream hypr-upstream alexsh; do
  check "$u no recibe wm-niri-personal" user_excludes_pack "$u"
done

printf '\n%d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
