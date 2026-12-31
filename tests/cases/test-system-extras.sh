#!/usr/bin/env bash
# Tests for runtime/lib/system-extras.sh (Bloque 1).

set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

PASS=0
FAIL=0

assert_eq() {
  local label="$1" expected="$2" actual="$3"
  if [[ $expected == "$actual" ]]; then
    echo "[OK]   $label"
    PASS=$((PASS + 1))
  else
    echo "[FAIL] $label (esperado='$expected', actual='$actual')" >&2
    FAIL=$((FAIL + 1))
  fi
}

assert_true() {
  local label="$1"
  shift
  if "$@"; then
    echo "[OK]   $label"
    PASS=$((PASS + 1))
  else
    echo "[FAIL] $label" >&2
    FAIL=$((FAIL + 1))
  fi
}

export RF_TMP_ROOT="$TMP_DIR/tmp"
mkdir -p "$RF_TMP_ROOT"

HAKU_ROOT="$REPO_ROOT"
# shellcheck source=runtime/lib/load.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/lib/load.sh"

ROOT="$TMP_DIR/rootfs"
mkdir -p "$ROOT/etc"
printf '[core]\nInclude = /etc/pacman.d/mirrorlist\n' > "$ROOT/etc/pacman.conf"
printf '127.0.0.1 localhost\n' > "$ROOT/etc/hosts"

MOCK_BIN="$TMP_DIR/bin"
mkdir -p "$MOCK_BIN"
MOCK_LOG="$TMP_DIR/systemctl.log"
MOCK_ENABLED="$TMP_DIR/enabled.txt"
: > "$MOCK_LOG"
: > "$MOCK_ENABLED"

cat > "$MOCK_BIN/systemctl" << EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$MOCK_LOG"
case "\${1:-}" in
  is-enabled)
    if grep -Fxq "\${@: -1}" "$MOCK_ENABLED" 2> /dev/null; then
      printf 'enabled\n'
      exit 0
    fi
    exit 1
    ;;
  enable)
    printf '%s\n' "\${@: -1}" >> "$MOCK_ENABLED"
    ;;
  list-unit-files)
    printf '%s enabled\n' "\$2"
    ;;
  is-active)
    printf 'active\n'
    ;;
  daemon-reload)
    exit 0
    ;;
esac
EOF
chmod +x "$MOCK_BIN/systemctl"

export SYSTEM_EXTRAS_ROOT="$ROOT"
export SYSTEM_EXTRAS_SYSTEMCTL="$MOCK_BIN/systemctl"
SYSTEM_EXTRAS_TRASH_USERS="$(id -un)"
export SYSTEM_EXTRAS_TRASH_USERS
export DRY_RUN=false
CHANGES=0

_has_safe_dir() {
  local out=""
  out="$(git config --file "$ROOT/etc/gitconfig" --get-all safe.directory)"
  grep -Fxq '/z-home-repos/*' <<< "$out"
}

# Run 1: converges everything cleanly
converge_system_extras
assert_true "Run 1 reports positive changes" test "$CHANGES" -gt 0
assert_true "gai.conf prefers IPv4" grep -Eq 'precedence ::ffff:0:0/96[[:space:]]+100' "$ROOT/etc/gai.conf"
assert_true "linuxmobile mirrorlist created" test -f "$ROOT/etc/pacman.d/linuxmobile-mirrorlist"
assert_true "linuxmobile added to pacman.conf" grep -Fxq '[linuxmobile]' "$ROOT/etc/pacman.conf"
assert_true "10-default-browser.conf written" grep -Fxq 'BROWSER=google-chrome-stable' "$ROOT/etc/environment.d/10-default-browser.conf"
assert_true "90-kaku-board.conf written" grep -Fxq 'OPENBOARD_STORE=/z/kaku-board/OpenBoard.sqlite' "$ROOT/etc/environment.d/90-kaku-board.conf"
assert_true "99-t3code.conf written" grep -Fxq 'T3CODE_TELEMETRY_ENABLED=false' "$ROOT/etc/environment.d/99-t3code.conf"
assert_true "hosts blocks ingest.t3.codes" grep -Fxq '0.0.0.0 ingest.t3.codes' "$ROOT/etc/hosts"
assert_true "etc/gitconfig has /z-home-repos/*" _has_safe_dir
assert_true "yt-audio installed executable" test -x "$ROOT/usr/local/bin/yt-audio"
assert_true "yt-common.sh installed" test -f "$ROOT/usr/local/lib/yt-tools/yt-common.sh"
assert_true "rf-night-shutdown installed" test -x "$ROOT/usr/local/bin/rf-night-shutdown"
assert_true "rf-gsr-block installed" test -x "$ROOT/usr/local/bin/rf-gsr-block"
assert_true "spicetify pacman hook installed" test -f "$ROOT/etc/pacman.d/hooks/spicetify-permissions.hook"
assert_true "omarchy-personal-update.timer installed" test -f "$ROOT/etc/systemd/system/omarchy-personal-update.timer"
assert_true "XDG trash dir created with mode 700" test "$(stat -c %a "$ROOT/.Trash-$(id -u)")" = "700"

# Run 2: strict idempotency (CHANGES=0)
CHANGES=0
converge_system_extras
assert_eq "Run 2 is strictly idempotent (CHANGES=0)" "0" "$CHANGES"

echo "---"
echo "Resultado: $PASS OK, $FAIL FAIL"
((FAIL == 0))
