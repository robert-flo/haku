#!/usr/bin/env bash
# Unit tests for runtime/lib/packs.sh and dotfiles/.chezmoidata/profiles.yaml.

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

assert_ok() {
  local label="$1"
  shift
  if "$@" > /dev/null 2>&1; then
    echo "[OK]   $label"
    PASS=$((PASS + 1))
  else
    echo "[FAIL] $label" >&2
    FAIL=$((FAIL + 1))
  fi
}

export HAKU_ROOT="$REPO_ROOT"
export RF_TMP_ROOT="$TMP_DIR"
export HOME="$TMP_DIR/home"
mkdir -p "$HOME"
# shellcheck source=runtime/lib/load.sh
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/runtime/lib/load.sh"

# 1. Profile resolution from profiles.yaml
assert_ok "niri declarado en profiles.yaml" packs_user_declared niri
assert_ok "hypr-upstream declarado en profiles.yaml" packs_user_declared hypr-upstream
assert_ok "alexsh declarado en profiles.yaml" packs_user_declared alexsh
assert_eq "niri incluye pack exclusivo 40-owner" "1" \
  "$(packs_list_for_user niri | grep -cx '40-owner')"
assert_eq "hypr-upstream NO incluye 40-owner ni 20-agents" "0" \
  "$(packs_list_for_user hypr-upstream | grep -cE '^(40-owner|20-agents)$' || true)"
assert_eq "hypr-upstream resuelve prefijo /opt/clavis-hyprland" "/opt/clavis-hyprland" \
  "$(packs_resolve_json hypr-upstream | jq -r '.shell.prefix')"
assert_eq "hypr-upstream resuelve sesión Clavis Hyprland" "Clavis Hyprland" \
  "$(packs_resolve_json hypr-upstream | jq -r '.shell.sddm_session')"
assert_eq "alexsh tiene 0 packs (externo)" "0" \
  "$(packs_list_for_user alexsh | wc -l)"

# 2. Synthetic packs dir: apply with --override-data-file + idempotency
SYNTH_PACKS="$TMP_DIR/packs"
mkdir -p "$SYNTH_PACKS/00-core/dot_config/demo" "$SYNTH_PACKS/wm-hypr-clavis/dot_config/hypr"
printf 'core=ok\n' > "$SYNTH_PACKS/00-core/dot_config/demo/core.conf"
printf 'prefix={{ .shell.prefix }}\nuser={{ .user.name }}\n' > "$SYNTH_PACKS/wm-hypr-clavis/dot_config/hypr/prefix.conf.tmpl"

export HAKU_PACKS_DIR="$SYNTH_PACKS"
export HAKU_PACKS_STATE_DIR="$TMP_DIR/state"
# shellcheck disable=SC2034
DRY_RUN=false
# shellcheck disable=SC2034
CHANGES=0

assert_ok "packs_apply_user aplica packs de hypr-upstream" packs_apply_user hypr-upstream
assert_eq "archivo de 00-core aterrizó en HOME" "core=ok" "$(cat "$HOME/.config/demo/core.conf")"
assert_eq "template renderizó shell.prefix" "prefix=/opt/clavis-hyprland" "$(head -n1 "$HOME/.config/hypr/prefix.conf")"
assert_eq "template renderizó user.name" "user=hypr-upstream" "$(tail -n1 "$HOME/.config/hypr/prefix.conf")"
assert_ok "estado boltdb creado para 00-core" test -f "$HAKU_PACKS_STATE_DIR/00-core.boltdb"
assert_ok "estado boltdb creado para wm-hypr-clavis" test -f "$HAKU_PACKS_STATE_DIR/wm-hypr-clavis.boltdb"

# 3. Collision gate catches overlapping destinations across packs
mkdir -p "$SYNTH_PACKS/shell-minimal/dot_config/demo"
printf 'collide=yes\n' > "$SYNTH_PACKS/shell-minimal/dot_config/demo/core.conf"
rc=0
packs_check_collisions hypr-upstream > /dev/null 2>&1 || rc=$?
assert_eq "collision gate aborta cuando dos packs reclaman el mismo archivo" "1" "$rc"
rm -rf "$SYNTH_PACKS/shell-minimal"

# 4. Orphan pack purge: remove a pack state DB no longer in profile
mkdir -p "$SYNTH_PACKS/legacy-removed/dot_config/orphan"
printf 'bye\n' > "$SYNTH_PACKS/legacy-removed/dot_config/orphan/old.conf"
mkdir -p "$HOME/.config/orphan"
printf 'bye\n' > "$HOME/.config/orphan/old.conf"
: > "$HAKU_PACKS_STATE_DIR/legacy-removed.boltdb"
# shellcheck disable=SC2034
CHANGES=0
assert_ok "packs_apply_user purga pack huérfano" packs_apply_user hypr-upstream
assert_eq "pack huérfano contó 1 cambio" "1" "$CHANGES"
assert_ok "archivo de pack huérfano eliminado" test ! -e "$HOME/.config/orphan/old.conf"
assert_ok "boltdb de pack huérfano eliminado" test ! -e "$HAKU_PACKS_STATE_DIR/legacy-removed.boltdb"

# 5. packs_show renders table cleanly
show_out="$(packs_show all)"
assert_ok "packs_show lista hypr-upstream" grep -q "hypr-upstream" <<< "$show_out"
assert_ok "packs_show lista Clavis Hyprland" grep -q "Clavis Hyprland" <<< "$show_out"

echo "Resumen test-packs: ${PASS} OK, ${FAIL} FAIL"
((FAIL == 0))
