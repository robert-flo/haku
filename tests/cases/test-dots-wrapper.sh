#!/usr/bin/env bash
# ==============================================================================
# test-dots-wrapper.sh — Verifica el wrapper `dots` (~/.local/bin/dots) en haku.
# Sandbox: no toca $HOME ni /z/haku ni la red.
# ==============================================================================
set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PACK="$REPO_ROOT/dotfiles/packs/10-cli"
DOTS="$PACK/dot_local/bin/executable_dots"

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
  if "$@"; then pass "$d"; else fail "$d"; fi
}

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

check "dots existe y es ejecutable" [ -x "$DOTS" ]
check "dots no hardcodea /home/<user>" [ -z "$(grep -F '/home/' "$DOTS" || true)" ]
if command -v shellcheck > /dev/null 2>&1; then
  check "dots pasa shellcheck" shellcheck "$DOTS"
fi

# --- Sandbox con binarios dobles (git, make, runtime/scripts/packs.sh) --------
sb="$(mktemp -d "$WORK/sb.XXXX")"
mkdir -p "$sb/bin" "$sb/source/dotfiles/.chezmoidata" "$sb/source/runtime/scripts" "$sb/logs"
: > "$sb/source/dotfiles/.chezmoidata/profiles.yaml"

cat > "$sb/bin/git" << EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$sb/logs/git.log"
if [[ "\$*" == *"rev-parse --is-inside-work-tree"* ]]; then
  exit 0
fi
if [[ "\$*" == *"status --porcelain"* ]]; then
  if [[ -f "$sb/dirty" ]]; then
    printf ' M README.md\n'
  fi
  exit 0
fi
exit 0
EOF

cat > "$sb/bin/make" << EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$sb/logs/make.log"
exit 0
EOF

cat > "$sb/source/runtime/scripts/packs.sh" << EOF
#!/usr/bin/env bash
printf 'DRY_RUN=%s %s\n' "\${DRY_RUN:-}" "\$*" >> "$sb/logs/packs.log"
exit 0
EOF

chmod +x "$sb/bin/git" "$sb/bin/make" "$sb/source/runtime/scripts/packs.sh"

run_dots() {
  USER="niri" HAKU_SOURCE="$sb/source" GIT_BIN="$sb/bin/git" MAKE_BIN="$sb/bin/make" "$DOTS" "$@"
}

# Caso 1: dots sin argumentos -> pull --ff-only origin main + packs.sh apply niri
: > "$sb/logs/git.log"
: > "$sb/logs/packs.log"
check "dots por defecto termina con 0" run_dots > /dev/null
check "dots por defecto hace git pull --ff-only origin main" grep -Fq -- "-C $sb/source pull --ff-only origin main" "$sb/logs/git.log"
check "dots por defecto invoca packs.sh apply niri" grep -Fxq "DRY_RUN=false apply niri " "$sb/logs/packs.log"

# Caso 2: dots -n -> omite pull + aplica packs
: > "$sb/logs/git.log"
: > "$sb/logs/packs.log"
check "dots -n termina con 0" run_dots -n > /dev/null
check "dots -n omite git pull" [ ! -s "$sb/logs/git.log" ]
check "dots -n invoca packs.sh apply" grep -Fxq "DRY_RUN=false apply niri " "$sb/logs/packs.log"

# Caso 3: dots --dry-run -> omite pull + DRY_RUN=true
: > "$sb/logs/git.log"
: > "$sb/logs/packs.log"
check "dots --dry-run termina con 0" run_dots --dry-run > /dev/null
check "dots --dry-run omite git pull" [ ! -s "$sb/logs/git.log" ]
check "dots --dry-run pasa DRY_RUN=true" grep -Fxq "DRY_RUN=true apply niri " "$sb/logs/packs.log"

# Caso 4: repo sucio -> avisa, omite pull, igual aplica
touch "$sb/dirty"
: > "$sb/logs/git.log"
: > "$sb/logs/packs.log"
dirty_err="$(run_dots 2>&1 > /dev/null || true)"
check "repo sucio: omite git pull" [ -z "$(grep -F 'pull --ff-only' "$sb/logs/git.log" || true)" ]
check "repo sucio: avisa claramente" grep -Fq 'cambios sin commit' <<< "$dirty_err"
check "repo sucio: igual aplica la copia local" grep -Fxq "DRY_RUN=false apply niri " "$sb/logs/packs.log"
rm -f "$sb/dirty"

# Caso 5: subcomandos diff, status, lose, managed, safe, morning, apply, pull, source
for sub in diff status lose managed safe; do
  : > "$sb/logs/packs.log"
  check "dots $sub 10-cli delega a packs.sh" run_dots "$sub" 10-cli
  check "dots $sub pasa pack 10-cli" grep -Fxq "DRY_RUN=false $sub niri 10-cli" "$sb/logs/packs.log"
done

: > "$sb/logs/packs.log"
check "dots morning delega a packs.sh morning" run_dots morning
check "dots morning pasa user y source" grep -Fxq "DRY_RUN=false morning niri $sb/source" "$sb/logs/packs.log"

: > "$sb/logs/git.log"
: > "$sb/logs/make.log"
check "dots apply 10-cli delega a make apply" run_dots -n apply 10-cli
check "dots apply pasa USER y PACK a make" grep -Fxq -- "-C $sb/source DRY_RUN=0 USER=niri PACK=10-cli apply" "$sb/logs/make.log"

: > "$sb/logs/git.log"
check "dots pull hace git pull sin aplicar" run_dots pull > /dev/null
check "dots pull invoca git pull --ff-only" grep -Fq -- "pull --ff-only origin main" "$sb/logs/git.log"

check "dots source imprime la fuente" [ "$(run_dots source)" = "$sb/source" ]
check "dots --help sale con 0" run_dots --help > /dev/null

rc=0
run_dots --opcion-invalida > /dev/null 2>&1 || rc=$?
check "opción inválida devuelve 2" [ "$rc" -eq 2 ]

printf '\n%d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
