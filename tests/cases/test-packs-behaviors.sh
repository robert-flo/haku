#!/usr/bin/env bash
# shellcheck disable=SC2016
# Behavioral contract tests ported from rf-dotfiles@fcd4dc8 and adapted to haku's
# modular pack architecture (Fase 4.3).

set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

PASS=0
FAIL=0

assert_ok() {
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

# 1. Android backup contract (packages.json + tailscaled/adbusers in system-extras)
for pkg in acl android-tools android-udev openssh rsync tailscale; do
  # shellcheck disable=SC2016
  assert_ok "packages.json incluye $pkg en official" \
    jq -e --arg p "$pkg" '.packages.official | index($p) != null' "$REPO_ROOT/assets/packages.json" > /dev/null
done
assert_ok "packages.json incluye linuxmobile/oxfmt, omarchy/opencode y omarchy/hunk" \
  jq -e '(.packages.official | index("linuxmobile/oxfmt") != null) and (.packages.official | index("omarchy/opencode") != null) and (.packages.official | index("omarchy/hunk") != null)' "$REPO_ROOT/assets/packages.json" > /dev/null
assert_ok "hooks mise redundantes de hunk y opencode fueron retirados" \
  bash -c 'test ! -e "$1/dotfiles/packs/10-cli/run_onchange_after_install-hunk.sh.tmpl" && test ! -e "$1/dotfiles/packs/20-agents/run_onchange_after_install-opencode.sh.tmpl"' _ "$REPO_ROOT"
for pkg in cloudflare-cf-cli devin-cli-bin grok-unified-bin mirasim-cli-bin rf-agent-skills rf-pixel-art ticktick-cli torrential-bin ttf-meslo-glow zaly-cli; do
  assert_ok "packages.json incluye $pkg en personal" \
    jq -e --arg p "$pkg" '.packages.personal | index($p) != null' "$REPO_ROOT/assets/packages.json" > /dev/null
done
dl_hooks="$(grep -rnE '(curl[[:space:]]+-|npm[[:space:]]+install[[:space:]]+-g|pnpm[[:space:]]+add[[:space:]]+-g|mise[[:space:]]+use[[:space:]]+-g)' "$REPO_ROOT"/dotfiles/packs/*/run_* 2> /dev/null || true)"
assert_eq "0 hooks descargadores imperativos (curl/npm/pnpm/mise) en dotfiles/packs/" "" "$dl_hooks"
assert_ok "packages.json no incluye ravn-home-common ni ravn-home-niri" \
  jq -e '([.packages.personal[]] | index("ravn-home-common") == null) and ([.packages.personal[]] | index("ravn-home-niri") == null)' "$REPO_ROOT/assets/packages.json" > /dev/null

# 2. kaku-board & OPENBOARD_STORE isolation (zero leaks outside 40-owner)
assert_ok "40-owner declara 90-kaku-board.conf con OPENBOARD_STORE" \
  grep -Fxq 'OPENBOARD_STORE=/z/kaku-board/OpenBoard.sqlite' "$REPO_ROOT/dotfiles/packs/40-owner/dot_config/environment.d/90-kaku-board.conf"
openboard_leaks="$(grep -rn --exclude-dir=40-owner "OPENBOARD_STORE" "$REPO_ROOT/dotfiles/packs" || true)"
assert_eq "0 fugas de OPENBOARD_STORE en dotfiles/packs/ fuera de 40-owner/" "" "$openboard_leaks"

# 3. sync-agent-mcps.py behavioral test (synthetic user alice + --group personal-agents)
MCP_HOME="$TMP_DIR/alice_home"
mkdir -p "$MCP_HOME"
MCP_MANIFEST="$REPO_ROOT/dotfiles/packs/20-agents/.chezmoidata/mcp-servers.json"
MCP_SCRIPT="$REPO_ROOT/dotfiles/packs/20-agents/scripts/sync-agent-mcps.py"
assert_ok "mcp-servers.json no hardcodea usuarios en personal-agents" \
  jq -e '.groups["personal-agents"] | length == 0' "$MCP_MANIFEST" > /dev/null
assert_ok "sync-agent-mcps.py converge para usuario sintético alice con --group personal-agents" \
  python3 "$MCP_SCRIPT" --manifest "$MCP_MANIFEST" --home "$MCP_HOME" --user alice --group personal-agents > /dev/null
assert_ok "sync-agent-mcps.py es idempotente (--check exit 0)" \
  python3 "$MCP_SCRIPT" --manifest "$MCP_MANIFEST" --home "$MCP_HOME" --user alice --group personal-agents --check > /dev/null
assert_ok "sync-agent-mcps.py creó ~/.gemini/config/mcp_config.json" \
  test -f "$MCP_HOME/.gemini/config/mcp_config.json"
assert_ok "alice sin --group owner no recibe servidor MCP openboard" \
  jq -e '.mcpServers | has("openboard") | not' "$MCP_HOME/.gemini/config/mcp_config.json" > /dev/null
MCP_OWNER_HOME="$TMP_DIR/owner_home"
mkdir -p "$MCP_OWNER_HOME"
assert_ok "sync-agent-mcps.py con --group owner incluye servidor MCP openboard" \
  bash -c 'python3 "$1" --manifest "$2" --home "$3" --user owner --group personal-agents --group owner > /dev/null && jq -e ".mcpServers | has(\"openboard\")" "$3/.gemini/config/mcp_config.json" > /dev/null' \
  _ "$MCP_SCRIPT" "$MCP_MANIFEST" "$MCP_OWNER_HOME"

# 4. dots wrapper & elio config hygiene
DOTS_BIN="$REPO_ROOT/dotfiles/packs/10-cli/dot_local/bin/executable_dots"
assert_ok "dots existe y es ejecutable" test -x "$DOTS_BIN"
assert_ok "dots --help responde limpio" bash -c '"$1" --help > /dev/null' _ "$DOTS_BIN"
assert_ok "elio config apunta a /z/haku y no a /z/rf-dotfiles" \
  bash -c 'grep -Fq "/z/haku" "$1" && ! grep -Fq "/z/rf-dotfiles" "$1"' _ "$REPO_ROOT/dotfiles/packs/10-cli/dot_config/elio/config.toml"

# 5. Niri rice isolation (10-cli vs wm-niri-personal vs wm-niri-vanilla)
assert_ok "wm-niri-personal posee rf-perf-mode, rf-perf-guard.timer y orbit-items.toml" \
  bash -c 'test -f "$1/dot_local/bin/executable_rf-perf-mode" && test -f "$1/dot_config/systemd/user/rf-perf-guard.timer" && test -f "$1/dot_config/noctalia/tools/orbit-items.toml"' \
  _ "$REPO_ROOT/dotfiles/packs/wm-niri-personal"
assert_ok "00-core no toca fish (solo mantiene environment.d/15-npm-prefix.conf.tmpl)" \
  bash -c 'test -z "$(find "$1/00-core" -path "*/fish/*")" && test -f "$1/00-core/dot_config/environment.d/15-npm-prefix.conf.tmpl"' \
  _ "$REPO_ROOT/dotfiles/packs"
assert_ok "shell-clavis posee npm-prefix.fish y no acopla drop-ins de 10-cli ni 20-agents" \
  bash -c 'test -f "$1/dot_config/fish/conf.d/npm-prefix.fish" && test ! -e "$1/dot_config/fish/conf.d/agy.fish" && test ! -e "$1/dot_config/fish/conf.d/atuin.fish" && test ! -e "$1/dot_config/fish/functions/yazi.fish"' \
  _ "$REPO_ROOT/dotfiles/packs/shell-clavis"
assert_ok "drop-ins desacoplados viven en 10-cli y 20-agents" \
  bash -c 'test -f "$1/10-cli/dot_config/fish/conf.d/atuin.fish" && test -f "$1/10-cli/dot_config/fish/functions/yazi.fish" && test -f "$1/20-agents/dot_config/fish/conf.d/agy.fish"' \
  _ "$REPO_ROOT/dotfiles/packs"
assert_ok "10-cli ya no contiene rf-perf-mode ni clavis-fish-theme" \
  bash -c 'test ! -e "$1/dot_local/bin/executable_rf-perf-mode" && test ! -e "$1/dot_local/share/clavis-fish-theme" && test ! -e "$1/dot_local/share/statindet-niri"' \
  _ "$REPO_ROOT/dotfiles/packs/10-cli"
assert_ok "wm-niri-vanilla incluye wants de clavis-shell y niri-portals.conf" \
  bash -c 'test -f "$1/dot_config/systemd/user/niri.service.wants/symlink_clavis-shell.service" && test -f "$1/dot_config/xdg-desktop-portal/niri-portals.conf"' \
  _ "$REPO_ROOT/dotfiles/packs/wm-niri-vanilla"

# 6. hicolor-icons state dir & seed-vscode-config strictness
# shellcheck disable=SC2016
assert_ok "hicolor-icons usa state_home/haku" \
  grep -Fq '$state_home/haku/hicolor-icons.list' "$REPO_ROOT/dotfiles/packs/30-apps/run_before_03-hicolor-icons.sh.tmpl"
assert_ok "seed-vscode-config no traga fallos con || true" \
  bash -c '! grep -Fq "|| true" "$1"' _ "$REPO_ROOT/dotfiles/packs/30-apps/run_after_seed-vscode-config.sh"

# 7. Zero hardcoded username/profile logic branches in dotfiles/packs/
rg_hits="$(grep -rnE '(\.chezmoi\.username|CHEZMOI_PROFILE|id -un|/home/niri)' "$REPO_ROOT/dotfiles/packs" || true)"
assert_eq "0 ramas de lógica por username/CHEZMOI_PROFILE/id -un//home/niri en dotfiles/packs/" "" "$rg_hits"

# 8. Zero legacy ejemplo scripts
assert_ok "0 directorios 00-ejemplo*/01-ejemplo* en dotfiles/.chezmoiscripts" \
  bash -c 'test ! -d "$1/00-ejemplo01" && test ! -d "$1/00-ejemplo02" && test ! -d "$1/01-ejemplo03"' \
  _ "$REPO_ROOT/dotfiles/.chezmoiscripts"

echo "Resumen test-packs-behaviors: ${PASS} OK, ${FAIL} FAIL"
((FAIL == 0))
