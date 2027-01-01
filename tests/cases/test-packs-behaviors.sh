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
assert_ok "packages.json incluye linuxmobile/oxfmt" \
  jq -e '.packages.official | index("linuxmobile/oxfmt") != null' "$REPO_ROOT/assets/packages.json" > /dev/null
assert_ok "packages.json no incluye ravn-home-common ni ravn-home-niri" \
  jq -e '([.packages.personal[]] | index("ravn-home-common") == null) and ([.packages.personal[]] | index("ravn-home-niri") == null)' "$REPO_ROOT/assets/packages.json" > /dev/null

# 2. kaku-board & OPENBOARD_STORE isolation
assert_ok "40-owner declara 90-kaku-board.conf con OPENBOARD_STORE" \
  grep -Fxq 'OPENBOARD_STORE=/z/kaku-board/OpenBoard.sqlite' "$REPO_ROOT/dotfiles/packs/40-owner/dot_config/environment.d/90-kaku-board.conf"
for sh_pack in shell-clavis shell-nyxuri shell-omarchy; do
  assert_ok "${sh_pack}/dot_bashrc no filtra OPENBOARD_STORE" \
    bash -c '! grep -q "OPENBOARD_STORE" "$1"' _ "$REPO_ROOT/dotfiles/packs/${sh_pack}/dot_bashrc"
done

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

# 4. dots wrapper & elio config hygiene
DOTS_BIN="$REPO_ROOT/dotfiles/packs/10-cli/dot_local/bin/executable_dots"
assert_ok "dots existe y es ejecutable" test -x "$DOTS_BIN"
assert_ok "dots --help responde limpio" bash -c '"$1" --help > /dev/null' _ "$DOTS_BIN"
assert_ok "elio config apunta a /z/haku y no a /z/rf-dotfiles" \
  bash -c 'grep -Fq "/z/haku" "$1" && ! grep -Fq "/z/rf-dotfiles" "$1"' _ "$REPO_ROOT/dotfiles/packs/10-cli/dot_config/elio/config.toml"

# 5. Niri rice isolation (10-cli vs wm-niri-personal vs wm-niri-vanilla)
assert_ok "wm-niri-personal posee rf-perf-mode y rf-perf-guard.timer" \
  bash -c 'test -f "$1/dot_local/bin/executable_rf-perf-mode" && test -f "$1/dot_config/systemd/user/rf-perf-guard.timer"' \
  _ "$REPO_ROOT/dotfiles/packs/wm-niri-personal"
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
