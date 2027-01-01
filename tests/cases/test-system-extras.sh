#!/usr/bin/env bash
# Tests for runtime/lib/system-extras.sh (Bloque 1 + Fase 1).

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
MOCK_MASKED="$TMP_DIR/masked.txt"
MOCK_PACMAN_LOG="$TMP_DIR/pacman.log"
MOCK_GROK_INSTALLED="$TMP_DIR/grok_installed"
: > "$MOCK_LOG"
: > "$MOCK_ENABLED"
: > "$MOCK_MASKED"
: > "$MOCK_PACMAN_LOG"
: > "$MOCK_GROK_INSTALLED"

cat > "$MOCK_BIN/systemctl" << EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$MOCK_LOG"
case "\${1:-}" in
  is-enabled)
    unit="\${@: -1}"
    quiet=0
    [[ " \$* " == *" --quiet "* ]] && quiet=1
    if grep -Fxq "\$unit" "$MOCK_MASKED" 2> /dev/null; then
      ((quiet == 0)) && printf 'masked\n'
      exit 1
    fi
    if grep -Fxq "\$unit" "$MOCK_ENABLED" 2> /dev/null; then
      ((quiet == 0)) && printf 'enabled\n'
      exit 0
    fi
    ((quiet == 0)) && printf 'disabled\n'
    exit 1
    ;;
  mask)
    printf '%s\n' "\${@: -1}" >> "$MOCK_MASKED"
    ;;
  disable)
    exit 0
    ;;
  enable)
    printf '%s\n' "\${@: -1}" >> "$MOCK_ENABLED"
    ;;
  list-unit-files)
    printf '%s enabled\n' "\$2"
    ;;
  is-active)
    unit="\${@: -1}"
    if grep -Fxq "\$unit" "$MOCK_ENABLED" 2> /dev/null; then
      printf 'active\n'
      exit 0
    fi
    exit 3
    ;;
  start|daemon-reload)
    exit 0
    ;;
esac
EOF

cat > "$MOCK_BIN/pacman" << EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$MOCK_PACMAN_LOG"
case "\${1:-}" in
  -Qq)
    [[ "\${2:-}" == "sddm" ]]
    ;;
  -Qi)
    [[ "\${2:-}" == "grok-cli" && -f "$MOCK_GROK_INSTALLED" ]]
    ;;
  -Rns)
    rm -f "$MOCK_GROK_INSTALLED"
    ;;
  -Sy)
    exit 0
    ;;
  -Qo)
    exit 1
    ;;
esac
EOF
chmod +x "$MOCK_BIN/systemctl" "$MOCK_BIN/pacman"

export SYSTEM_EXTRAS_ROOT="$ROOT"
export SYSTEM_EXTRAS_SYSTEMCTL="$MOCK_BIN/systemctl"
export SYSTEM_EXTRAS_PACMAN_BIN="$MOCK_BIN/pacman"
unset SYSTEM_EXTRAS_TRASH_USERS
export DRY_RUN=false
CHANGES=0

_has_safe_dir() {
  local out=""
  out="$(git config --file "$ROOT/etc/gitconfig" --get-all safe.directory)"
  grep -Fxq '/z-home-repos/*' <<< "$out"
}

# Run 1: converges everything cleanly (without SYSTEM_EXTRAS_TRASH_USERS or yq)
converge_system_extras
assert_true "Run 1 reports positive changes" test "$CHANGES" -gt 0
assert_true "gai.conf prefers IPv4" grep -Eq 'precedence ::ffff:0:0/96[[:space:]]+100' "$ROOT/etc/gai.conf"
assert_true "linuxmobile mirrorlist created" test -f "$ROOT/etc/pacman.d/linuxmobile-mirrorlist"
assert_true "linuxmobile added to pacman.conf" grep -Fxq '[linuxmobile]' "$ROOT/etc/pacman.conf"
assert_true "linuxmobile uses SigLevel = Optional DatabaseOptional" grep -Fxq 'SigLevel = Optional DatabaseOptional' "$ROOT/etc/pacman.conf"
assert_true "pacman -Sy ran after adding linuxmobile" grep -Fxq -- '-Sy --noconfirm' "$MOCK_PACMAN_LOG"
assert_true "10-default-browser.conf written" grep -Fxq 'BROWSER=google-chrome-stable' "$ROOT/etc/environment.d/10-default-browser.conf"
assert_true "90-kaku-board.conf NOT written to /etc/environment.d" test ! -f "$ROOT/etc/environment.d/90-kaku-board.conf"
assert_true "99-t3code.conf written" grep -Fxq 'T3CODE_TELEMETRY_ENABLED=false' "$ROOT/etc/environment.d/99-t3code.conf"
assert_true "hosts blocks ingest.t3.codes" grep -Fxq '0.0.0.0 ingest.t3.codes' "$ROOT/etc/hosts"
assert_true "etc/gitconfig has /z-home-repos/*" _has_safe_dir
assert_true "SDDM enabled and greetd masked" grep -Fxq 'mask greetd' "$MOCK_LOG"
assert_true "SDDM enable --force called" grep -Fxq 'enable --force sddm' "$MOCK_LOG"
assert_true "grok-cli purged via pacman -Rns" grep -Fxq -- '-Rns --noconfirm grok-cli' "$MOCK_PACMAN_LOG"
assert_true "assets/system-extras retired (D4 -> workstation-converge)" test ! -d "$REPO_ROOT/assets/system-extras"
assert_true "omarchy-personal-update.timer enabled" grep -Fxq 'enable --now omarchy-personal-update.timer' "$MOCK_LOG"
assert_true "rf-night-shutdown.service enabled for boot" grep -Fxq 'enable rf-night-shutdown.service' "$MOCK_LOG"
assert_true "rf-gsr-block.service started immediately" grep -Fxq 'start rf-gsr-block.service' "$MOCK_LOG"

# Verify _sysex_xdg_trash reads .profiles.users via jq without SYSTEM_EXTRAS_TRASH_USERS or yq
# even in CI/Docker where the current user (runner/tester) is not in production profiles.yaml.
if jq -e --arg u "$(id -un)" '.profiles.users | has($u)' <<< "$HAKU_CONFIG" > /dev/null 2>&1; then
  assert_true "XDG trash dir created with mode 700 (from HAKU_CONFIG via jq)" test "$(stat -c %a "$ROOT/.Trash-$(id -u)")" = "700"
else
  TRASH_ROOT="$TMP_DIR/trash_rootfs"
  mkdir -p "$TRASH_ROOT"
  # shellcheck disable=SC2016
  bash -c '
    set -Eeuo pipefail
    HAKU_ROOT="$1"
    source "$1/runtime/lib/log.sh"
    source "$1/runtime/lib/system-extras.sh"
    HAKU_CONFIG="$(jq -n --arg u "$(id -un)" "{profiles:{users:{(\$u):{}}}}")"
    export SYSTEM_EXTRAS_ROOT="$2"
    unset SYSTEM_EXTRAS_TRASH_USERS
    DRY_RUN=false
    CHANGES=0
    _sysex_xdg_trash
  ' _ "$REPO_ROOT" "$TRASH_ROOT"
  assert_true "XDG trash dir created with mode 700 (from HAKU_CONFIG via jq)" test "$(stat -c %a "$TRASH_ROOT/.Trash-$(id -u)")" = "700"
fi

# Run 2: strict idempotency (CHANGES=0)
CHANGES=0
converge_system_extras
assert_eq "Run 2 is strictly idempotent (CHANGES=0)" "0" "$CHANGES"

# Legacy orphan hook cleanup: removes unowned /etc/pacman.d/hooks/spicetify-permissions.hook
mkdir -p "$ROOT/etc/pacman.d/hooks"
printf '[Trigger]\n' > "$ROOT/etc/pacman.d/hooks/spicetify-permissions.hook"
CHANGES=0
_sysex_cleanup_legacy_hooks
assert_eq "legacy spicetify hook cleanup counts 1 change" "1" "$CHANGES"
assert_true "legacy spicetify hook removed" test ! -e "$ROOT/etc/pacman.d/hooks/spicetify-permissions.hook"
CHANGES=0
_sysex_cleanup_legacy_hooks
assert_eq "legacy spicetify hook cleanup is idempotent" "0" "$CHANGES"

echo "---"
echo "Resultado: $PASS OK, $FAIL FAIL"
((FAIL == 0))
