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
niri_no_mutations_on_pass2() {
  [[ ! -s "$SB_NIRI/postinstall.log" ]] &&
    [[ ! -s "$SB_NIRI/systemctl.log" ]] &&
    [[ ! -s "$SB_NIRI/pkill.log" ]]
}
check "wm-niri-personal: segunda corrida sync sale 0" run_niri_sync > /dev/null
check "wm-niri-personal: segunda corrida hace 0 mutaciones/llamadas" niri_no_mutations_on_pass2

# 5. Non-owner isolation end-to-end: running full session-sync for niri-classic
#    never touches KAKU_BOARD_STORE or writes rf-kaku-board-sync units.
cat > "$SB_BAT/bin/grok" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' '[{"name":"tinyfish"}]'
EOF
cat > "$SB_BAT/bin/agy" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' '[{"name":"cloudflare"}]'
EOF
chmod +x "$SB_BAT/bin/grok" "$SB_BAT/bin/agy"

NON_OWNER_STORE="$WORK/forbidden-store/OpenBoard.sqlite"
env \
  PATH="$SB_BAT/bin:$PATH" \
  BAT_BIN="$SB_BAT/bin/bat" \
  FAKE_BAT_LOG="$SB_BAT/bat.log" \
  FAKE_POSTINSTALL_LOG="$SB_NIRI/postinstall.log" \
  XDG_CONFIG_HOME="$SB_NIRI/home/.config" \
  XDG_CACHE_HOME="$SB_BAT/home/.cache" \
  HAKU_SESSION_SYNC_STATE_DIR="$WORK/classic-state" \
  HAKU_SESSION_SYNC_SKIP_SYSTEM_SKILLS="true" \
  HAKU_SESSION_SYNC_GRAPHICAL="false" \
  HAKU_SESSION_SYNC_USER_SYSTEMD="false" \
  SPLAYER_DESKTOP_SRC="$WORK/no-splayer.desktop" \
  RF_HICOLOR_DESKTOP_DIRS="$WORK/no-hicolor-apps" \
  RF_HICOLOR_SEARCH_ROOTS="$WORK/no-hicolor-icons" \
  VSCODE_CONFIG_SHARE_DIR="$WORK/no-vscode-share" \
  SPOTIFY_DIR="$WORK/no-spotify" \
  KAKU_BOARD_STORE="$NON_OWNER_STORE" \
  RF_KAKU_BOARD_STORE="$NON_OWNER_STORE" \
  "$HAKU_BIN" session-sync --user niri-classic --home "$SB_NIRI/home" > /dev/null

check "aislamiento 40-owner: niri-classic jamás crea KAKU_BOARD_STORE" [ ! -e "$NON_OWNER_STORE" ]
check "aislamiento 40-owner: niri-classic jamás recibe rf-kaku-board-sync.timer" \
  [ ! -e "$SB_NIRI/home/.config/systemd/user/rf-kaku-board-sync.timer" ]

# 6. 20-agents: 0 run_* hooks left + 2-pass strict idempotency across all 7 modules
check "dotfiles/packs/20-agents tiene 0 archivos run_*" \
  [ -z "$(find "$REPO_ROOT/dotfiles/packs/20-agents" -name 'run_*' -print -quit)" ]

for mod_name in \
  20-agents/agent-mcps \
  20-agents/cursor-attribution \
  20-agents/agy-statusline \
  20-agents/cursor-statusline \
  20-agents/grok-statusline \
  20-agents/zaly-config \
  20-agents/monocode-provider; do
  check "niri lista $mod_name" grep -Fxq "$mod_name" <<< "$niri_list"
done

SB_AGENTS="$WORK/sb-agents"
mkdir -p \
  "$SB_AGENTS/home/.local/bin" \
  "$SB_AGENTS/home/.gemini/config/plugins/cloudflare/skills/cf-cli" \
  "$SB_AGENTS/home/.cursor" \
  "$SB_AGENTS/home/.config/zaly" \
  "$SB_AGENTS/state"
printf '# cf-cli\n' > "$SB_AGENTS/home/.gemini/config/plugins/cloudflare/skills/cf-cli/SKILL.md"
printf '%s\n' '{"version":1,"attribution":{"attributeCommitsToAgent":true,"attributePRsToAgent":true},"statusLine":{"type":"command","command":"'"$SB_AGENTS/home"'/.config/cursor/statusline.sh"}}' \
  > "$SB_AGENTS/home/.cursor/cli-config.json"
printf '%s\n' '{"resources":{"demo":{"configHash":"123"}}}' > "$SB_AGENTS/home/.config/zaly/config.json"

python3 - "$SB_AGENTS/mono.db" << 'PY'
import json
import sqlite3
import sys

con = sqlite3.connect(sys.argv[1])
con.execute("create table settings (key text primary key, value text not null)")
workspace = {
    "window": {"size": [10, 20]},
    "preferences": {"default_provider": None, "binary_paths": {}, "theme": "dark"},
}
con.execute("insert into settings values ('workspace', ?)", (json.dumps(workspace),))
con.commit()
PY

cat > "$SB_AGENTS/home/.local/bin/grok" << 'EOF'
#!/usr/bin/env bash
if [[ "${1:-} ${2:-}" == "plugin list" ]]; then
  if [[ -f "${FAKE_GROK_PLUGIN_FLAG:?}" ]]; then
    printf '%s\n' '[{"name":"tinyfish"}]'
  else
    printf '%s\n' '[]'
  fi
  exit 0
fi
if [[ "${1:-} ${2:-}" == "plugin install" ]]; then
  touch "${FAKE_GROK_PLUGIN_FLAG:?}"
  exit 0
fi
exit 0
EOF
cat > "$SB_AGENTS/home/.local/bin/agy" << 'EOF'
#!/usr/bin/env bash
if [[ "${1:-} ${2:-}" == "plugin list" ]]; then
  printf '%s\n' '[{"name":"cloudflare"}]'
  exit 0
fi
exit 0
EOF
chmod +x "$SB_AGENTS/home/.local/bin/grok" "$SB_AGENTS/home/.local/bin/agy"

run_agents_sync() {
  env \
    PATH="$SB_AGENTS/home/.local/bin:$PATH" \
    XDG_CONFIG_HOME="$SB_AGENTS/home/.config" \
    HAKU_SESSION_SYNC_STATE_DIR="$SB_AGENTS/state" \
    HAKU_SESSION_SYNC_SKIP_SYSTEM_SKILLS="true" \
    FAKE_GROK_PLUGIN_FLAG="$SB_AGENTS/tinyfish.installed" \
    MONOCODE_DB="$SB_AGENTS/mono.db" \
    MONOCODE_OPENCODE_BIN="$SB_AGENTS/home/.local/share/mise/shims/opencode" \
    "$HAKU_BIN" session-sync --user niri-classic --home "$SB_AGENTS/home" --only 20-agents "$@"
}

rc=0
run_agents_sync --check > /dev/null 2>&1 || rc=$?
check "20-agents: --check antes de sync devuelve exit 1" [ "$rc" -eq 1 ]

check "20-agents: primera corrida sync sale 0" run_agents_sync > /dev/null
check "20-agents: --check tras primera corrida devuelve exit 0" run_agents_sync --check > /dev/null

inode_agy="$(stat -c %i "$SB_AGENTS/home/.gemini/antigravity-cli/settings.json")"
inode_cur="$(stat -c %i "$SB_AGENTS/home/.cursor/cli-config.json")"
inode_grok="$(stat -c %i "$SB_AGENTS/home/.grok/config.toml")"
inode_zaly="$(stat -c %i "$SB_AGENTS/home/.config/zaly/config.json")"
inode_mcp="$(stat -c %i "$SB_AGENTS/home/.gemini/config/mcp_config.json")"

agents_inodes_unchanged() {
  [[ $inode_agy == "$(stat -c %i "$SB_AGENTS/home/.gemini/antigravity-cli/settings.json")" ]] &&
    [[ $inode_cur == "$(stat -c %i "$SB_AGENTS/home/.cursor/cli-config.json")" ]] &&
    [[ $inode_grok == "$(stat -c %i "$SB_AGENTS/home/.grok/config.toml")" ]] &&
    [[ $inode_zaly == "$(stat -c %i "$SB_AGENTS/home/.config/zaly/config.json")" ]] &&
    [[ $inode_mcp == "$(stat -c %i "$SB_AGENTS/home/.gemini/config/mcp_config.json")" ]]
}

check "20-agents: segunda corrida sync sale 0" run_agents_sync > /dev/null
check "20-agents: segunda corrida preserva inodes de los 5 archivos JSON/TOML" agents_inodes_unchanged
check "20-agents: zaly conserva resources y mcp tras sync completo" \
  jq -e '.resources.demo.configHash == "123" and (.mcp | type == "object")' "$SB_AGENTS/home/.config/zaly/config.json" > /dev/null
check "20-agents: cursor retiró statusLine legado y dejó attribution en false" \
  jq -e '(has("statusLine") | not) and .attribution.attributeCommitsToAgent == false' "$SB_AGENTS/home/.cursor/cli-config.json" > /dev/null
check "20-agents: skill cf-cli enlazada en ~/.agents/skills" \
  [ -L "$SB_AGENTS/home/.agents/skills/cf-cli" ]

# 7. 30-apps: 0 run_* hooks left in 30-apps (and across ALL dotfiles/packs/) +
#    2-pass strict idempotency across all 9 semantic 30-apps modules
check "dotfiles/packs/30-apps tiene 0 archivos run_*" \
  [ -z "$(find "$REPO_ROOT/dotfiles/packs/30-apps" -name 'run_*' -print -quit)" ]
check "dotfiles/packs completo tiene 0 archivos run_*" \
  [ -z "$(find "$REPO_ROOT/dotfiles/packs" -name 'run_*' -print -quit)" ]

for mod_name in \
  30-apps/splayer-desktop \
  30-apps/zen-containers \
  30-apps/zen-webapp-shortcuts \
  30-apps/browser-launchers \
  30-apps/hicolor-icons \
  30-apps/kde-service-cache \
  30-apps/pipewire-graphical-only \
  30-apps/vscode-seed \
  30-apps/spicetify-theme; do
  check "niri lista $mod_name" grep -Fxq "$mod_name" <<< "$niri_list"
done

SB_APPS="$WORK/sb-apps"
mkdir -p \
  "$SB_APPS/bin" \
  "$SB_APPS/state" \
  "$SB_APPS/home/.config/zen/demo.Default" \
  "$SB_APPS/home/.config/systemd/user/default.target.wants" \
  "$SB_APPS/home/.config/spicetify" \
  "$SB_APPS/vscode-share" \
  "$SB_APPS/spotify/Apps"
: > "$SB_APPS/calls.log"

cat > "$SB_APPS/splayer-src.desktop" << 'EOF'
[Desktop Entry]
Name=SPlayer-Next
Exec=/usr/local/bin/splayer-next %U
Icon=splayer-next
EOF
printf '%s\n' '{"version":4,"lastUserContextId":0,"identities":[]}' > "$SB_APPS/home/.config/zen/demo.Default/containers.json"
ln -s /dev/null "$SB_APPS/home/.config/systemd/user/default.target.wants/pipewire.service"
printf '{"editor.fontSize":14}\n' > "$SB_APPS/vscode-share/settings.json"
printf '[{"key":"ctrl+k"}]\n' > "$SB_APPS/vscode-share/keybindings.json"
printf '<Menu></Menu>\n' > "$SB_APPS/arch-applications.menu"

cat > "$SB_APPS/home/.config/spicetify/config-xpui.ini" << EOF
[Setting]
spotify_path = $SB_APPS/spotify
prefs_path = $SB_APPS/home/.config/spotify/prefs
[Patch]
EOF
: > "$SB_APPS/spotify/Apps/xpui.spa"
cat > "$SB_APPS/spotify/spotify" << 'EOF'
#!/usr/bin/env bash
echo "Spotify version 1.3.8.620.gdeadbeef, Copyright (c) 2026, Spotify Ltd"
EOF
chmod +x "$SB_APPS/spotify/spotify"

cat > "$SB_APPS/bin/seed-vscode-config" << 'EOF'
#!/usr/bin/env bash
printf 'seed-vscode-config %s\n' "$*" >> "${FAKE_APPS_LOG:?}"
if [[ ${1:-} == "--dry-run" ]]; then
  exit 0
fi
mkdir -p "${VSCODE_CONFIG_USER_DIR:?}" "${VSCODE_CONFIG_STATE_DIR:?}"
cp "${VSCODE_CONFIG_SHARE_DIR:?}/settings.json" "$VSCODE_CONFIG_USER_DIR/settings.json"
cp "${VSCODE_CONFIG_SHARE_DIR:?}/keybindings.json" "$VSCODE_CONFIG_USER_DIR/keybindings.json"
date -Is > "${VSCODE_CONFIG_MARKER:?}"
EOF
cat > "$SB_APPS/bin/kbuildsycoca6" << 'EOF'
#!/usr/bin/env bash
printf 'kbuildsycoca6 %s\n' "$*" >> "${FAKE_APPS_LOG:?}"
exit 0
EOF
cat > "$SB_APPS/bin/spicetify" << 'EOF'
#!/usr/bin/env bash
printf 'spicetify %s\n' "$*" >> "${FAKE_APPS_LOG:?}"
rm -f "${SPOTIFY_DIR:?}/Apps"/*.spa
mkdir -p "$SPOTIFY_DIR/Apps/xpui"
printf '\n[Backup]\nversion = 1.3.8.620.gdeadbeef\nwith = 2.46.7\n' >> "$HOME/.config/spicetify/config-xpui.ini"
EOF
cat > "$SB_APPS/bin/systemctl" << 'EOF'
#!/usr/bin/env bash
if [[ ${1:-} == "--user" && ${2:-} == "is-active" ]]; then
  exit 3
fi
printf 'systemctl %s\n' "$*" >> "${FAKE_APPS_LOG:?}"
exit 0
EOF
chmod +x "$SB_APPS/bin/seed-vscode-config" "$SB_APPS/bin/kbuildsycoca6" "$SB_APPS/bin/spicetify" "$SB_APPS/bin/systemctl"

run_apps_sync() {
  env \
    PATH="$SB_APPS/bin:$PATH" \
    FAKE_APPS_LOG="$SB_APPS/calls.log" \
    XDG_CONFIG_HOME="$SB_APPS/home/.config" \
    XDG_DATA_HOME="$SB_APPS/home/.local/share" \
    XDG_STATE_HOME="$SB_APPS/home/.local/state" \
    XDG_CACHE_HOME="$SB_APPS/home/.cache" \
    HAKU_SESSION_SYNC_STATE_DIR="$SB_APPS/state" \
    HAKU_SESSION_SYNC_GRAPHICAL="true" \
    HAKU_SESSION_SYNC_USER_SYSTEMD="true" \
    SPLAYER_DESKTOP_SRC="$SB_APPS/splayer-src.desktop" \
    SPLAYER_DESKTOP_DEST="$SB_APPS/home/.local/share/applications/top.imsyy.splayer_next.desktop" \
    RF_HICOLOR_DESKTOP_DIRS="$SB_APPS/empty-desktop-dir" \
    RF_HICOLOR_SEARCH_ROOTS="$SB_APPS/empty-icons-dir" \
    RF_HICOLOR_SKIP_RELOAD="1" \
    KDE_CACHE_BIN="$SB_APPS/bin/kbuildsycoca6" \
    KDE_ARCH_MENU="$SB_APPS/arch-applications.menu" \
    BROWSER_LAUNCHERS_SYSTEMCTL="$SB_APPS/bin/systemctl" \
    VSCODE_SEED_BIN="$SB_APPS/bin/seed-vscode-config" \
    VSCODE_CONFIG_SHARE_DIR="$SB_APPS/vscode-share" \
    SPOTIFY_DIR="$SB_APPS/spotify" \
    "$HAKU_BIN" session-sync --user niri-classic --home "$SB_APPS/home" --only 30-apps "$@"
}

rc=0
run_apps_sync --check > /dev/null 2>&1 || rc=$?
check "30-apps: --check antes de sync devuelve exit 1" [ "$rc" -eq 1 ]

check "30-apps: primera corrida sync sale 0" run_apps_sync > /dev/null
check "30-apps: retiró pipewire.service de default.target.wants" \
  [ ! -e "$SB_APPS/home/.config/systemd/user/default.target.wants/pipewire.service" ]
check "30-apps: creó 7 lanzadores Zen + override splayer" \
  [ -f "$SB_APPS/home/.local/share/applications/whatsapp-theprimeagen.desktop" ]
check "30-apps: --check tras primera corrida devuelve exit 0" run_apps_sync --check > /dev/null

: > "$SB_APPS/calls.log"
inode_zen="$(stat -c %i "$SB_APPS/home/.config/zen/demo.Default/containers.json")"
inode_wa="$(stat -c %i "$SB_APPS/home/.local/share/applications/whatsapp-theprimeagen.desktop")"
inode_sp="$(stat -c %i "$SB_APPS/home/.local/share/applications/top.imsyy.splayer_next.desktop")"

apps_pass2_clean() {
  [[ ! -s "$SB_APPS/calls.log" ]] &&
    [[ $inode_zen == "$(stat -c %i "$SB_APPS/home/.config/zen/demo.Default/containers.json")" ]] &&
    [[ $inode_wa == "$(stat -c %i "$SB_APPS/home/.local/share/applications/whatsapp-theprimeagen.desktop")" ]] &&
    [[ $inode_sp == "$(stat -c %i "$SB_APPS/home/.local/share/applications/top.imsyy.splayer_next.desktop")" ]]
}
check "30-apps: segunda corrida sync sale 0" run_apps_sync > /dev/null
check "30-apps: segunda corrida hace 0 invocaciones externas y preserva inodes" apps_pass2_clean

printf '\n%d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
