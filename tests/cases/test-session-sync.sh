#!/usr/bin/env bash
# ==============================================================================
# test-session-sync.sh — Contract & 100% 2-pass idempotency suite for
# `haku session-sync` (`session-sync/` engine + systemd --user unit + migrated
# modules from 10-cli, 40-owner, and wm-niri-personal).
# ==============================================================================
set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
HAKU_BIN="$REPO_ROOT/bin/haku"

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
  local label="$1"
  shift
  if "$@"; then
    pass "$label"
  else
    fail "$label"
  fi
}

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# 1. Structural & systemd --user unit checks
UNIT_FILE="$REPO_ROOT/dotfiles/packs/00-core/dot_config/systemd/user/haku-session-sync.service"
UNIT_WANTS="$REPO_ROOT/dotfiles/packs/00-core/dot_config/systemd/user/graphical-session.target.wants/symlink_haku-session-sync.service"

check "haku-session-sync.service existe en 00-core" [ -f "$UNIT_FILE" ]
check "haku-session-sync.service ejecuta /z/haku/bin/haku session-sync" \
  grep -Fxq 'ExecStart=/z/haku/bin/haku session-sync' "$UNIT_FILE"
check "symlink graphical-session.target.wants apunta a ../haku-session-sync.service" \
  [ "$(cat "$UNIT_WANTS")" = "../haku-session-sync.service" ]
check "10-cli, 40-owner y wm-niri-personal tienen 0 archivos run_*" \
  [ -z "$(find "$REPO_ROOT/dotfiles/packs/10-cli" "$REPO_ROOT/dotfiles/packs/40-owner" "$REPO_ROOT/dotfiles/packs/wm-niri-personal" -name 'run_*' -print -quit)" ]

# 2. CLI flags: --help, --list, pack isolation from profiles.yaml
help_mentions_session_sync() {
  local help_out=""
  help_out="$("$HAKU_BIN" session-sync --help)"
  grep -Fq "haku session-sync" <<< "$help_out"
}
check "haku session-sync --help responde exit 0" help_mentions_session_sync

niri_list="$("$HAKU_BIN" session-sync --user niri --list)"
classic_list="$("$HAKU_BIN" session-sync --user niri-classic --list)"
omarchy_list="$("$HAKU_BIN" session-sync --user omarchy --list)"

check "niri lista 10-cli/bat-theme-cache" grep -Fxq '10-cli/bat-theme-cache' <<< "$niri_list"
check "niri lista 40-owner/kaku-board-database" grep -Fxq '40-owner/kaku-board-database' <<< "$niri_list"
check "niri lista 40-owner/kaku-board-sync-timer" grep -Fxq '40-owner/kaku-board-sync-timer' <<< "$niri_list"
check "niri lista wm-niri-personal/clavis-postinstall" grep -Fxq 'wm-niri-personal/clavis-postinstall' <<< "$niri_list"
check "niri lista wm-niri-personal/notification-daemon-mask" grep -Fxq 'wm-niri-personal/notification-daemon-mask' <<< "$niri_list"

classic_lacks_owner_modules() {
  ! grep -Fq "40-owner/" <<< "$classic_list"
}
check "niri-classic NO lista ningún módulo de 40-owner" classic_lacks_owner_modules
check "omarchy (sin packs con session-sync) lista 0 módulos" [ -z "$omarchy_list" ]

rc=0
"$HAKU_BIN" session-sync --user niri-classic --only 40-owner > /dev/null 2>&1 || rc=$?
check "niri-classic pidiendo --only 40-owner falla por aislamiento de packs" [ "$rc" -ne 0 ]

# 3. 10-cli/bat-theme-cache: 2-pass strict idempotency + --dry-run + --check
SB_BAT="$WORK/sb-bat"
mkdir -p "$SB_BAT/home/.config/bat/themes" "$SB_BAT/bin" "$SB_BAT/state"
cp "$REPO_ROOT/dotfiles/packs/10-cli/dot_config/bat/themes/Blade Runner.tmTheme" \
  "$SB_BAT/home/.config/bat/themes/Blade Runner.tmTheme"
: > "$SB_BAT/bat.log"

cat > "$SB_BAT/bin/bat" << 'EOF'
#!/usr/bin/env bash
if [[ ${1:-} == "--version" ]]; then
  printf 'bat 0.25.0\n'
  exit 0
fi
printf '%s\n' "$*" >> "${FAKE_BAT_LOG:?}"
if [[ ${1:-} == "cache" && ${2:-} == "--build" ]]; then
  mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}/bat"
  printf 'binary-theme-cache\n' > "${XDG_CACHE_HOME:-$HOME/.cache}/bat/themes.bin"
  exit 0
fi
exit 1
EOF
chmod +x "$SB_BAT/bin/bat"

run_bat_sync() {
  env \
    PATH="$SB_BAT/bin:$PATH" \
    BAT_BIN="$SB_BAT/bin/bat" \
    FAKE_BAT_LOG="$SB_BAT/bat.log" \
    XDG_CONFIG_HOME="$SB_BAT/home/.config" \
    XDG_CACHE_HOME="$SB_BAT/home/.cache" \
    HAKU_SESSION_SYNC_STATE_DIR="$SB_BAT/state" \
    "$HAKU_BIN" session-sync --user niri-classic --home "$SB_BAT/home" --only 10-cli "$@"
}

rc=0
run_bat_sync --check > /dev/null 2>&1 || rc=$?
check "bat-theme-cache: --check antes de primera corrida devuelve exit 1 (pendiente)" [ "$rc" -eq 1 ]

check "bat-theme-cache: --dry-run sale 0" run_bat_sync --dry-run > /dev/null
check "bat-theme-cache: --dry-run no ejecuta bat cache --build" [ ! -s "$SB_BAT/bat.log" ]

check "bat-theme-cache: primera corrida sync sale 0" run_bat_sync > /dev/null
check "bat-theme-cache: primera corrida construyó themes.bin" [ -f "$SB_BAT/home/.cache/bat/themes.bin" ]
check "bat-theme-cache: bat cache --build invocado exactamente 1 vez" \
  [ "$(wc -l < "$SB_BAT/bat.log" | tr -d ' ')" = "1" ]

check "bat-theme-cache: --check tras primera corrida devuelve exit 0 (convergente)" \
  run_bat_sync --check > /dev/null

: > "$SB_BAT/bat.log"
check "bat-theme-cache: segunda corrida sync es 100% idempotente (exit 0)" run_bat_sync > /dev/null
check "bat-theme-cache: segunda corrida NO vuelve a invocar bat cache --build" [ ! -s "$SB_BAT/bat.log" ]

printf '<!-- theme changed -->\n' >> "$SB_BAT/home/.config/bat/themes/Blade Runner.tmTheme"
rc=0
run_bat_sync --check > /dev/null 2>&1 || rc=$?
check "bat-theme-cache: --check detecta cambio en .tmTheme (exit 1)" [ "$rc" -eq 1 ]

# 4. wm-niri-personal (clavis-postinstall + notification-daemon-mask): 2-pass idempotency
SB_NIRI="$WORK/sb-niri"
mkdir -p "$SB_NIRI/home/.local/bin" "$SB_NIRI/home/.config/niri" "$SB_NIRI/home/.config/systemd/user" "$SB_NIRI/bin" "$SB_NIRI/state"
printf '// niri config\n' > "$SB_NIRI/home/.config/niri/config.kdl"
for unit in mako swaync dunst; do
  ln -sfn /dev/null "$SB_NIRI/home/.config/systemd/user/${unit}.service"
done
: > "$SB_NIRI/postinstall.log"
: > "$SB_NIRI/systemctl.log"
: > "$SB_NIRI/pkill.log"

cat > "$SB_NIRI/home/.local/bin/niri-dotfiles-postinstall" << 'EOF'
#!/usr/bin/env bash
printf 'postinstall HOME=%s\n' "$HOME" >> "${FAKE_POSTINSTALL_LOG:?}"
EOF
cat > "$SB_NIRI/bin/systemctl" << 'EOF'
#!/usr/bin/env bash
if [[ ${1:-} == "--user" && ${2:-} == "show-environment" ]]; then
  exit 0
fi
if [[ ${1:-} == "--user" && ${2:-} == "is-active" ]]; then
  exit 3
fi
printf '%s\n' "$*" >> "${FAKE_SYSTEMCTL_LOG:?}"
exit 0
EOF
cat > "$SB_NIRI/bin/pgrep" << 'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat > "$SB_NIRI/bin/pkill" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${FAKE_PKILL_LOG:?}"
exit 0
EOF
chmod +x "$SB_NIRI/home/.local/bin/niri-dotfiles-postinstall" "$SB_NIRI/bin/systemctl" "$SB_NIRI/bin/pgrep" "$SB_NIRI/bin/pkill"

run_niri_sync() {
  env \
    XDG_CONFIG_HOME="$SB_NIRI/home/.config" \
    HAKU_SESSION_SYNC_STATE_DIR="$SB_NIRI/state" \
    HAKU_SESSION_SYNC_GRAPHICAL="false" \
    HAKU_SESSION_SYNC_USER_SYSTEMD="true" \
    NOTIFICATION_MASK_SYSTEMCTL="$SB_NIRI/bin/systemctl" \
    NOTIFICATION_MASK_PGREP="$SB_NIRI/bin/pgrep" \
    NOTIFICATION_MASK_PKILL="$SB_NIRI/bin/pkill" \
    FAKE_POSTINSTALL_LOG="$SB_NIRI/postinstall.log" \
    FAKE_SYSTEMCTL_LOG="$SB_NIRI/systemctl.log" \
    FAKE_PKILL_LOG="$SB_NIRI/pkill.log" \
    "$HAKU_BIN" session-sync --user niri-classic --home "$SB_NIRI/home" --only wm-niri-personal "$@"
}

rc=0
run_niri_sync --check > /dev/null 2>&1 || rc=$?
check "wm-niri-personal: --check antes de sync devuelve exit 1" [ "$rc" -eq 1 ]

check "wm-niri-personal: primera corrida sync sale 0" run_niri_sync > /dev/null
check "wm-niri-personal: ejecutó niri-dotfiles-postinstall 1 vez" \
  [ "$(wc -l < "$SB_NIRI/postinstall.log" | tr -d ' ')" = "1" ]
check "wm-niri-personal: recargó y detuvo daemons en primera corrida" \
  grep -Fq -- '--user stop mako.service swaync.service dunst.service' "$SB_NIRI/systemctl.log"

check "wm-niri-personal: --check tras sync devuelve exit 0" run_niri_sync --check > /dev/null

: > "$SB_NIRI/postinstall.log"
: > "$SB_NIRI/systemctl.log"
: > "$SB_NIRI/pkill.log"
check "wm-niri-personal: segunda corrida sync sale 0" run_niri_sync > /dev/null
check "wm-niri-personal: segunda corrida hace 0 mutaciones/llamadas" \
  [ ! -s "$SB_NIRI/postinstall.log" ] && [ ! -s "$SB_NIRI/systemctl.log" ] && [ ! -s "$SB_NIRI/pkill.log" ]

# 5. Non-owner isolation end-to-end: running full session-sync for niri-classic
#    never touches KAKU_BOARD_STORE or writes rf-kaku-board-sync units.
NON_OWNER_STORE="$WORK/forbidden-store/OpenBoard.sqlite"
env \
  PATH="$SB_BAT/bin:$PATH" \
  BAT_BIN="$SB_BAT/bin/bat" \
  FAKE_BAT_LOG="$SB_BAT/bat.log" \
  FAKE_POSTINSTALL_LOG="$SB_NIRI/postinstall.log" \
  XDG_CONFIG_HOME="$SB_NIRI/home/.config" \
  XDG_CACHE_HOME="$SB_BAT/home/.cache" \
  HAKU_SESSION_SYNC_STATE_DIR="$WORK/classic-state" \
  HAKU_SESSION_SYNC_GRAPHICAL="false" \
  HAKU_SESSION_SYNC_USER_SYSTEMD="false" \
  KAKU_BOARD_STORE="$NON_OWNER_STORE" \
  RF_KAKU_BOARD_STORE="$NON_OWNER_STORE" \
  "$HAKU_BIN" session-sync --user niri-classic --home "$SB_NIRI/home" > /dev/null

check "aislamiento 40-owner: niri-classic jamás crea KAKU_BOARD_STORE" [ ! -e "$NON_OWNER_STORE" ]
check "aislamiento 40-owner: niri-classic jamás recibe rf-kaku-board-sync.timer" \
  [ ! -e "$SB_NIRI/home/.config/systemd/user/rf-kaku-board-sync.timer" ]

printf '\n%d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
