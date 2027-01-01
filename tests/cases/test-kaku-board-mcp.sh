#!/usr/bin/env bash
# Behavioral contract test for KakuBoard MCP wrapper (40-owner) and
# sync-agent-mcps.py openboard gating (20-agents + 40-owner).

set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MCP_BIN="$REPO_ROOT/dotfiles/packs/40-owner/dot_local/bin/executable_rf-kaku-board-mcp"
MANIFEST="$REPO_ROOT/dotfiles/packs/20-agents/.chezmoidata/mcp-servers.json"
SYNC_PY="$REPO_ROOT/dotfiles/packs/20-agents/scripts/sync-agent-mcps.py"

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
  if "$@" > /dev/null 2>&1; then pass "$d"; else fail "$d"; fi
}

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

check "rf-kaku-board-mcp existe y es ejecutable" test -x "$MCP_BIN"
check "rf-kaku-board-mcp pasa bash -n" bash -n "$MCP_BIN"

# 1. Wrapper refuses missing DB without creating it
rc=0
OPENBOARD_STORE="$WORK/does-not-exist.sqlite" bash "$MCP_BIN" mcp > /dev/null 2>&1 || rc=$?
check "rf-kaku-board-mcp rechaza store inexistente (exit != 0)" test "$rc" -ne 0
check "rf-kaku-board-mcp no crea el archivo al rechazar" test ! -e "$WORK/does-not-exist.sqlite"

# 2. Wrapper refuses corrupt/empty file
printf 'not a sqlite db\n' > "$WORK/corrupt.sqlite"
rc=0
OPENBOARD_STORE="$WORK/corrupt.sqlite" bash "$MCP_BIN" mcp > /dev/null 2>&1 || rc=$?
check "rf-kaku-board-mcp rechaza store corrupto (exit != 0)" test "$rc" -ne 0

# 3. sync-agent-mcps.py gates openboard exclusively to --group owner
NO_OWNER_HOME="$WORK/no_owner"
OWNER_HOME="$WORK/owner"
mkdir -p "$NO_OWNER_HOME" "$OWNER_HOME"

python3 "$SYNC_PY" --manifest "$MANIFEST" --home "$NO_OWNER_HOME" --user niri-classic --group personal-agents > /dev/null
check "niri-classic sin --group owner: AGY no recibe openboard" jq -e '.mcpServers | has("openboard") | not' "$NO_OWNER_HOME/.gemini/config/mcp_config.json"
check "niri-classic sin --group owner: Cursor no recibe openboard" jq -e '(.mcpServers // {}) | has("openboard") | not' "$NO_OWNER_HOME/.cursor/mcp.json"
check "niri-classic sin --group owner: OpenCode no recibe openboard" jq -e '(.mcp.servers // {}) | has("openboard") | not' "$NO_OWNER_HOME/.config/opencode/opencode.json"

python3 "$SYNC_PY" --manifest "$MANIFEST" --home "$OWNER_HOME" --user niri --group personal-agents --group owner > /dev/null
check "niri con --group owner: AGY recibe openboard" jq -e '.mcpServers.openboard.command == "rf-kaku-board-mcp"' "$OWNER_HOME/.gemini/config/mcp_config.json"
check "niri con --group owner: Cursor recibe openboard" jq -e '.mcpServers.openboard.command == "rf-kaku-board-mcp"' "$OWNER_HOME/.cursor/mcp.json"
check "niri con --group owner: OpenCode recibe openboard" jq -e '.mcp.servers.openboard.command[0] == "rf-kaku-board-mcp"' "$OWNER_HOME/.config/opencode/opencode.json"
check "niri con --group owner: Grok recibe openboard" grep -Fq '[mcp_servers.openboard]' "$OWNER_HOME/.grok/config.toml"
check "niri con --group owner: Zaly recibe openboard" jq -e '.mcp.openboard.command == "rf-kaku-board-mcp"' "$OWNER_HOME/.config/zaly/config.json"
check "niri con --group owner es idempotente (--check exit 0)" python3 "$SYNC_PY" --manifest "$MANIFEST" --home "$OWNER_HOME" --user niri --group personal-agents --group owner --check

printf '\n%d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
