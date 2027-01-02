#!/usr/bin/env bash
# ==============================================================================
# test-statusline-hooks.sh — verifica que los hooks run_after de statusline
# (agy, cursor-agent y grok) corran en cada apply, reparen la configuración
# si la app recrea el archivo, conserven el resto y sean idempotentes.
# cursor-agent se retira. Grok se instala en todas las secciones menos guest
# y sandbox.
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PACK="$REPO_ROOT/dotfiles/packs/20-agents"
MOD_DIR="$REPO_ROOT/session-sync/modules/20-agents"
AGY_HOOK="$MOD_DIR/agy-statusline.sh"
CURSOR_HOOK="$MOD_DIR/cursor-statusline.sh"
GROK_HOOK="$MOD_DIR/grok-statusline.sh"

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
  local d="$1"; shift
  if "$@" > /dev/null; then pass "$d"; else fail "$d"; fi
}

for tool in jq python3; do
  command -v "$tool" > /dev/null || {
    echo "falta $tool" >&2; exit 1
  }
done

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fresh_home() {
  rm -rf "${WORK:?}/$1"
  mkdir -p "$WORK/$1"
  printf '%s' "$WORK/$1"
}
render_hook() {
  local mod="$1" h="$2" out="$3" disposable="${4:-false}"
  cat > "$out" << EOF
#!/usr/bin/env bash
export HOME="$h"
export SS_HOME="$h"
export SS_USER="niri"
export SS_DISPOSABLE="$disposable"
export SS_PACK_DIR="$PACK"
exec bash "$mod" "\${1:-sync}"
EOF
  chmod +x "$out"
}

# --- Checks estáticos ---------------------------------------------------------
check "agy módulo existe y es ejecutable" [ -x "$AGY_HOOK" ]
check "agy módulo no es run_onchange" [ -z "$(basename "$AGY_HOOK" | grep -F onchange || true)" ]
check "agy módulo sin rutas /home/ hardcodeadas" [ -z "$(grep -F '/home/' "$AGY_HOOK" || true)" ]
check "agy hook antiguo en dotfiles/packs/20-agents eliminado" [ ! -e "$PACK/run_after_configure-agy-statusline.sh.tmpl" ]

check "cursor módulo existe y es ejecutable" [ -x "$CURSOR_HOOK" ]
check "cursor módulo no es run_onchange" [ -z "$(basename "$CURSOR_HOOK" | grep -F onchange || true)" ]
check "cursor módulo sin rutas /home/ hardcodeadas" [ -z "$(grep -F '/home/' "$CURSOR_HOOK" || true)" ]
check "cursor hook antiguo en dotfiles/packs/20-agents eliminado" [ ! -e "$PACK/run_after_configure-cursor-statusline.sh.tmpl" ]
check "cursor módulo retira el statusline" grep -F -q 'del(.statusLine)' "$CURSOR_HOOK"

check "grok módulo existe y es ejecutable" [ -x "$GROK_HOOK" ]
check "grok módulo no es run_onchange" [ -z "$(basename "$GROK_HOOK" | grep -F onchange || true)" ]
check "grok módulo sin rutas /home/ hardcodeadas" [ -z "$(grep -F '/home/' "$GROK_HOOK" || true)" ]
check "grok módulo omite usuarios disposable" grep -F -q 'is_disposable == "true"' "$GROK_HOOK"
check "el script de cursor-agent ya no está en la fuente" [ ! -e "$PACK/dot_config/cursor/executable_statusline.sh" ]
check "el script de grok está en la fuente" [ -x "$PACK/dot_grok/executable_statusline.sh" ]

# --- AGY: archivo ausente -----------------------------------------------------
h="$(fresh_home agy-missing)"
render_hook "$AGY_HOOK" "$h" "$h/hook.sh"
check "agy render sin placeholders" [ -z "$(grep -F '{{' "$h/hook.sh" || true)" ]
check "agy ausente: termina con 0" bash "$h/hook.sh"
cfg="$h/.gemini/antigravity-cli/settings.json"
# shellcheck disable=SC2016
check "agy ausente: crea settings.json con statusLine y colorScheme dark" \
  jq -e --arg cmd "$h/.config/agy/statusline.sh" \
  '.statusLine == {type: "command", command: $cmd, stack_with_default: false} and .colorScheme == "dark"' "$cfg"
check "agy ausente: permisos 600" [ "$(stat -c %a "$cfg")" == "600" ]

# --- AGY: archivo recreado sin statusLine (caso real) -------------------------
h="$(fresh_home agy-reset)"
mkdir -p "$h/.gemini/antigravity-cli"
cfg="$h/.gemini/antigravity-cli/settings.json"
cat > "$cfg" << 'JSON'
{
  "allowNonWorkspaceAccess": true,
  "toolPermission": "always-proceed",
  "trustedWorkspaces": ["/", "/tmp"]
}
JSON
chmod 600 "$cfg"
render_hook "$AGY_HOOK" "$h" "$h/hook.sh"
check "agy recreado: termina con 0" bash "$h/hook.sh"
# shellcheck disable=SC2016
check "agy recreado: inyecta statusLine" \
  jq -e --arg cmd "$h/.config/agy/statusline.sh" \
  '.statusLine == {type: "command", command: $cmd, stack_with_default: false}' "$cfg"
check "agy recreado: conserva claves existentes" \
  jq -e '.allowNonWorkspaceAccess == true and .toolPermission == "always-proceed" and (.trustedWorkspaces | length) == 2' "$cfg"
check "agy recreado: conserva permisos 600" [ "$(stat -c %a "$cfg")" == "600" ]

# --- AGY: idempotencia (no reescribe si ya coincide) --------------------------
inode1="$(stat -c %i "$cfg")"
sum1="$(sha256sum "$cfg")"
check "agy segunda corrida: termina con 0" bash "$h/hook.sh"
check "agy segunda corrida: mismo inode" [ "$inode1" == "$(stat -c %i "$cfg")" ]
check "agy segunda corrida: mismo contenido" [ "$sum1" == "$(sha256sum "$cfg")" ]

# --- AGY: JSON inválido no se trunca ------------------------------------------
h="$(fresh_home agy-invalid)"
mkdir -p "$h/.gemini/antigravity-cli"
cfg="$h/.gemini/antigravity-cli/settings.json"
printf '{"broken": ' > "$cfg"
bad_sum="$(sha256sum "$cfg")"
render_hook "$AGY_HOOK" "$h" "$h/hook.sh"
rc=0
bash "$h/hook.sh" > /dev/null 2>&1 || rc=$?
check "agy inválido: falla con código != 0" [ "$rc" -ne 0 ]
check "agy inválido: no modifica el archivo" [ "$bad_sum" == "$(sha256sum "$cfg")" ]

# --- CURSOR: retira solo el statusLine de este repo ---------------------------
h="$(fresh_home cursor-two-files)"
mkdir -p "$h/.cursor" "$h/.config/cursor"
printf '%s\n' '{"version":1,"attribution":{"attributeCommitsToAgent":false},"statusLine":{"type":"command","command":"'"$h"'/.config/cursor/statusline.sh"}}' > "$h/.cursor/cli-config.json"
printf '%s\n' '{"version":1,"statusLine":{"type":"command","command":"/opt/otro/statusline.sh"}}' > "$h/.config/cursor/cli-config.json"
chmod 644 "$h/.cursor/cli-config.json" "$h/.config/cursor/cli-config.json"
render_hook "$CURSOR_HOOK" "$h" "$h/hook.sh"
check "cursor render sin placeholders" [ -z "$(grep -F '{{' "$h/hook.sh" || true)" ]
check "cursor dos archivos: termina con 0" bash "$h/hook.sh"
check "cursor dos archivos: quita el statusLine de este repo" \
  jq -e 'has("statusLine") | not' "$h/.cursor/cli-config.json"
check "cursor dos archivos: ~/.cursor conserva attribution" \
  jq -e '.attribution.attributeCommitsToAgent == false' "$h/.cursor/cli-config.json"
check "cursor dos archivos: no toca otro statusLine" \
  jq -e '.statusLine.command == "/opt/otro/statusline.sh"' "$h/.config/cursor/cli-config.json"

# --- CURSOR: idempotencia (no reescribe si ya no está) ------------------------
c_inode1="$(stat -c %i "$h/.cursor/cli-config.json")"
c_inode2="$(stat -c %i "$h/.config/cursor/cli-config.json")"
check "cursor segunda corrida: termina con 0" bash "$h/hook.sh"
check "cursor segunda corrida: ~/.cursor mismo inode" [ "$c_inode1" == "$(stat -c %i "$h/.cursor/cli-config.json")" ]
check "cursor segunda corrida: ~/.config/cursor mismo inode" [ "$c_inode2" == "$(stat -c %i "$h/.config/cursor/cli-config.json")" ]

# --- CURSOR: sin cli-config no crea archivos ----------------------------------
h="$(fresh_home cursor-missing)"
render_hook "$CURSOR_HOOK" "$h" "$h/hook.sh"
check "cursor ausente: termina con 0" bash "$h/hook.sh"
check "cursor ausente: no crea ~/.cursor/cli-config.json" [ ! -e "$h/.cursor/cli-config.json" ]

# --- CURSOR: JSON inválido no se trunca ---------------------------------------
h="$(fresh_home cursor-invalid)"
mkdir -p "$h/.cursor"
printf '{"broken": ' > "$h/.cursor/cli-config.json"
bad_sum="$(sha256sum "$h/.cursor/cli-config.json")"
render_hook "$CURSOR_HOOK" "$h" "$h/hook.sh"
rc=0
bash "$h/hook.sh" > /dev/null 2>&1 || rc=$?
check "cursor inválido: falla con código != 0" [ "$rc" -ne 0 ]
check "cursor inválido: no modifica el archivo" [ "$bad_sum" == "$(sha256sum "$h/.cursor/cli-config.json")" ]

# --- GROK: crea la sección y conserva el resto --------------------------------
h="$(fresh_home grok-existing)"
mkdir -p "$h/.grok"
printf '%s\n' '[ui]' 'permission_mode = "always-approve"' > "$h/.grok/config.toml"
chmod 600 "$h/.grok/config.toml"
render_hook "$GROK_HOOK" "$h" "$h/hook.sh"
check "grok render sin placeholders" [ -z "$(grep -F '{{' "$h/hook.sh" || true)" ]
check "grok este usuario no sale antes" [ -z "$(grep -F 'Statusline de Grok omitido' "$h/hook.sh" || true)" ]
check "grok existente: termina con 0" bash "$h/hook.sh"
check "grok existente: deja el comando" grep -F -q 'command = "~/.grok/statusline.sh"' "$h/.grok/config.toml"
check "grok existente: deja refresh_interval" grep -F -q 'refresh_interval = 300' "$h/.grok/config.toml"
check "grok existente: conserva permission_mode" grep -F -q 'permission_mode = "always-approve"' "$h/.grok/config.toml"
check "grok existente: conserva permisos 600" [ "$(stat -c %a "$h/.grok/config.toml")" == "600" ]

g_inode="$(stat -c %i "$h/.grok/config.toml")"
g_sum="$(sha256sum "$h/.grok/config.toml")"
check "grok segunda corrida: termina con 0" bash "$h/hook.sh"
check "grok segunda corrida: mismo inode" [ "$g_inode" == "$(stat -c %i "$h/.grok/config.toml")" ]
check "grok segunda corrida: mismo contenido" [ "$g_sum" == "$(sha256sum "$h/.grok/config.toml")" ]

# --- GROK: archivo ausente ----------------------------------------------------
h="$(fresh_home grok-missing)"
render_hook "$GROK_HOOK" "$h" "$h/hook.sh"
check "grok ausente: termina con 0" bash "$h/hook.sh"
check "grok ausente: crea config.toml con la sección" grep -F -q '[ui.status_line]' "$h/.grok/config.toml"

# --- GROK: conserva el canal unificado ----------------------------------------
h="$(fresh_home grok-unified)"
mkdir -p "$h/.grok"
cat > "$h/.grok/config.toml" << 'EOF'
[cli]
channel = "unified"
installer = "internal"

[cli.channels.unified]
binary = "agent-host"

[ui]
permission_mode = "always-approve"
EOF
chmod 600 "$h/.grok/config.toml"
render_hook "$GROK_HOOK" "$h" "$h/hook.sh"
check "grok unificado: termina con 0" bash "$h/hook.sh"
check "grok unificado: conserva channel" grep -Fq 'channel = "unified"' "$h/.grok/config.toml"
check "grok unificado: conserva [cli.channels.unified]" grep -Fq '[cli.channels.unified]' "$h/.grok/config.toml"
check "grok unificado: deja el statusline" grep -Fq 'command = "~/.grok/statusline.sh"' "$h/.grok/config.toml"

# --- GROK: perfil disposable se omite -----------------------------------------
h="$(fresh_home grok-disposable)"
render_hook "$GROK_HOOK" "$h" "$h/hook.sh" true
check "grok disposable: termina con 0" bash "$h/hook.sh"
check "grok disposable: no crea config.toml" [ ! -e "$h/.grok/config.toml" ]

printf '\n%d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
