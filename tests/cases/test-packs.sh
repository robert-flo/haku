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
assert_eq "alexsh managed no lista packs ajenos" "0" \
  "$(packs_managed alexsh | wc -l)"
assert_eq "nyxuri no recibe 10-cli ni 30-apps ni 00-core" "0" \
  "$(packs_list_for_user nyxuri | grep -cE '^(10-cli|30-apps|00-core|20-agents)$' || true)"
assert_eq "niri recibe 05-identity" "1" \
  "$(packs_list_for_user niri | grep -cx '05-identity')"
assert_eq "niri-upstream no recibe 05-identity ni 00-core" "0" \
  "$(packs_list_for_user niri-upstream | grep -cE '^(05-identity|00-core)$' || true)"

# 2. Synthetic packs dir: apply with --override-data-file + idempotency
SYNTH_PACKS="$TMP_DIR/packs"
mkdir -p "$SYNTH_PACKS/shell-minimal/dot_config/demo" "$SYNTH_PACKS/wm-hypr-clavis/dot_config/hypr"
printf 'core=ok\n' > "$SYNTH_PACKS/shell-minimal/dot_config/demo/core.conf"
printf 'prefix={{ .shell.prefix }}\nuser={{ .user.name }}\ncz_user={{ .chezmoi.username }}\ncz_home={{ .chezmoi.homeDir }}\n' > "$SYNTH_PACKS/wm-hypr-clavis/dot_config/hypr/prefix.conf.tmpl"

export HAKU_PACKS_DIR="$SYNTH_PACKS"
export HAKU_PACKS_STATE_DIR="$TMP_DIR/state"
# shellcheck disable=SC2034
DRY_RUN=false
# shellcheck disable=SC2034
CHANGES=0

assert_ok "packs_apply_user aplica packs de hypr-upstream" packs_apply_user hypr-upstream
assert_eq "archivo de shell-minimal aterrizó en HOME" "core=ok" "$(cat "$HOME/.config/demo/core.conf")"
assert_eq "template renderizó shell.prefix" "prefix=/opt/clavis-hyprland" "$(sed -n '1p' "$HOME/.config/hypr/prefix.conf")"
assert_eq "template renderizó user.name" "user=hypr-upstream" "$(sed -n '2p' "$HOME/.config/hypr/prefix.conf")"
assert_eq "override honra chezmoi.username" "cz_user=hypr-upstream" "$(sed -n '3p' "$HOME/.config/hypr/prefix.conf")"
assert_eq "override honra chezmoi.homeDir" "cz_home=/home/hypr-upstream" "$(sed -n '4p' "$HOME/.config/hypr/prefix.conf")"
assert_ok "estado boltdb creado para shell-minimal" test -f "$HAKU_PACKS_STATE_DIR/shell-minimal.boltdb"
assert_ok "estado boltdb creado para wm-hypr-clavis" test -f "$HAKU_PACKS_STATE_DIR/wm-hypr-clavis.boltdb"

# 3. Collision gate catches overlapping destinations across packs
mkdir -p "$SYNTH_PACKS/wm-hypr-clavis/dot_config/demo"
printf 'collide=yes\n' > "$SYNTH_PACKS/wm-hypr-clavis/dot_config/demo/core.conf"
rc=0
packs_check_collisions hypr-upstream > /dev/null 2>&1 || rc=$?
assert_eq "collision gate aborta cuando dos packs reclaman el mismo archivo" "1" "$rc"
rm -rf "$SYNTH_PACKS/wm-hypr-clavis/dot_config/demo"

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

# 4b. Orphan pack purge when the pack directory was already deleted from the repo
mkdir -p "$SYNTH_PACKS/deleted-from-repo/dot_config/vanished"
printf 'gone\n' > "$SYNTH_PACKS/deleted-from-repo/dot_config/vanished/item.conf"
chezmoi --source "$SYNTH_PACKS/deleted-from-repo" \
  --config "$TMP_DIR/vanished.toml" \
  --persistent-state "$HAKU_PACKS_STATE_DIR/deleted-from-repo.boltdb" \
  apply --force
assert_ok "archivo de pack a borrar existe antes de purgar" test -f "$HOME/.config/vanished/item.conf"
rm -rf "$SYNTH_PACKS/deleted-from-repo"
# shellcheck disable=SC2034
CHANGES=0
assert_ok "packs_apply_user purga pack borrado del repo usando boltdb" packs_apply_user hypr-upstream
assert_eq "pack borrado del repo contó 1 cambio" "1" "$CHANGES"
assert_ok "archivo de pack borrado del repo eliminado" test ! -e "$HOME/.config/vanished/item.conf"
assert_ok "boltdb de pack borrado del repo eliminado" test ! -e "$HAKU_PACKS_STATE_DIR/deleted-from-repo.boltdb"

# 5. packs_show renders table cleanly
show_out="$(packs_show all)"
assert_ok "packs_show lista hypr-upstream" grep -q "hypr-upstream" <<< "$show_out"
assert_ok "packs_show lista Clavis Hyprland" grep -q "Clavis Hyprland" <<< "$show_out"

# 6. Daily multi-pack helpers: managed, status, lose, diff, safe, single-pack apply, morning
managed_out="$(packs_managed hypr-upstream)"
assert_ok "packs_managed incluye [shell-minimal] .config/demo/core.conf" grep -Fq "[shell-minimal] .config/demo/core.conf" <<< "$managed_out"
assert_ok "packs_managed incluye [wm-hypr-clavis] .config/hypr/prefix.conf" grep -Fq "[wm-hypr-clavis] .config/hypr/prefix.conf" <<< "$managed_out"

assert_ok "packs_lose devuelve 0 cuando no hay drift local" packs_lose hypr-upstream

# Introduce local drift on a managed file
printf 'core=modified_locally\n' > "$HOME/.config/demo/core.conf"
status_out="$(packs_status hypr-upstream)"
assert_ok "packs_status detecta drift en [shell-minimal]" grep -Fq "[shell-minimal]" <<< "$status_out"

diff_out="$(packs_diff hypr-upstream shell-minimal)"
assert_ok "packs_diff muestra cambio local en shell-minimal" grep -Fq "modified_locally" <<< "$diff_out"

rc=0
lose_out="$(packs_lose hypr-upstream 2>&1)" || rc=$?
assert_eq "packs_lose devuelve 1 cuando un archivo local se pisaría" "1" "$rc"
assert_ok "packs_lose reporta [shell-minimal] .config/demo/core.conf" grep -Fq "[shell-minimal] .config/demo/core.conf" <<< "$lose_out"

rc=0
packs_safe_apply hypr-upstream > /dev/null 2>&1 || rc=$?
assert_eq "packs_safe_apply aborta con drift local" "1" "$rc"
assert_ok "packs_safe_apply no sobrescribió edición local" grep -Fq "modified_locally" "$HOME/.config/demo/core.conf"

# Single-pack apply with --force overwrites cleanly
assert_ok "packs_apply_selected aplica solo shell-minimal con --force" packs_apply_selected hypr-upstream shell-minimal
assert_ok "packs_apply_selected restauró core=ok" grep -Fxq "core=ok" "$HOME/.config/demo/core.conf"
assert_ok "packs_safe_apply pasa cuando lose está vacío" packs_safe_apply hypr-upstream

morning_out="$(DRY_RUN=true packs_morning hypr-upstream "$REPO_ROOT")"
assert_ok "packs_morning reporta user hypr-upstream" grep -Fq "user:    hypr-upstream" <<< "$morning_out"
assert_ok "packs_morning reporta packs activos" grep -Fq "packs:" <<< "$morning_out"

# 7. packs_ignored y packs_reset_onchange_state
assert_ok "packs_ignored funciona para hypr-upstream" packs_ignored hypr-upstream
assert_eq "packs_managed alexsh devuelve 0 líneas" "" "$(packs_managed alexsh)"

cat > "$SYNTH_PACKS/shell-minimal/run_onchange_after_touch.sh" << 'EOF'
#!/usr/bin/env bash
printf 'ran\n' >> "$HOME/.onchange-counter"
EOF
chmod +x "$SYNTH_PACKS/shell-minimal/run_onchange_after_touch.sh"
assert_ok "run_onchange corre en el primer apply" packs_apply_selected hypr-upstream shell-minimal
assert_eq "run_onchange ejecutó 1 vez" "1" "$(wc -l < "$HOME/.onchange-counter" | tr -d ' ')"
assert_ok "segundo apply sin reset no re-ejecuta run_onchange" packs_apply_selected hypr-upstream shell-minimal
assert_eq "run_onchange sigue en 1 ejecución" "1" "$(wc -l < "$HOME/.onchange-counter" | tr -d ' ')"
assert_ok "packs_reset_onchange_state limpia entryState" packs_reset_onchange_state hypr-upstream shell-minimal
assert_ok "apply tras reset re-ejecuta run_onchange" packs_apply_selected hypr-upstream shell-minimal
assert_eq "run_onchange ejecutó 2 veces tras reset" "2" "$(wc -l < "$HOME/.onchange-counter" | tr -d ' ')"

# 8. HAKU_PACKS_EXCLUDE_SCRIPTS en packs_apply_selected y aislamiento de apply_args
assert_ok "reset onchange para probar HAKU_PACKS_EXCLUDE_SCRIPTS" packs_reset_onchange_state hypr-upstream shell-minimal
_test_apply_exclude_scripts() {
  HAKU_PACKS_EXCLUDE_SCRIPTS=true packs_apply_selected hypr-upstream shell-minimal
}
assert_ok "packs_apply_selected respeta HAKU_PACKS_EXCLUDE_SCRIPTS=true" _test_apply_exclude_scripts
assert_eq "run_onchange no se ejecutó con HAKU_PACKS_EXCLUDE_SCRIPTS=true" "2" "$(wc -l < "$HOME/.onchange-counter" | tr -d ' ')"

_test_purge_no_leak() {
  local -a apply_args=(sentinel)
  : > "$HAKU_PACKS_STATE_DIR/leak-check.boltdb"
  DRY_RUN=true HAKU_PACKS_EXCLUDE_SCRIPTS=true _packs_purge_orphans hypr-upstream "$HAKU_PACKS_STATE_DIR" "$SYNTH_PACKS" "$TMP_DIR/unused.json" shell-minimal wm-hypr-clavis > /dev/null
  rm -f "$HAKU_PACKS_STATE_DIR/leak-check.boltdb"
  ((${#apply_args[@]} == 1)) && [[ ${apply_args[0]} == "sentinel" ]]
}
assert_ok "_packs_purge_orphans no contamina apply_args del caller" _test_purge_no_leak

echo "Resumen test-packs: ${PASS} OK, ${FAIL} FAIL"
((FAIL == 0))
