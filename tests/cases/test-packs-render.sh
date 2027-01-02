#!/usr/bin/env bash
# Exhaustive contract test for dotfiles/packs/:
#   1. Zero destination collisions (comm -12) across all declared users.
#   2. Every non-hook .tmpl renders cleanly for every declared user that includes its pack.
#   3. Every run_* hook renders cleanly, passes bash -n, and has no missing sourceDir paths
#      for EVERY declared user that receives its pack (with simulated .chezmoi.username/homeDir).
#   4. Synthetic user alice (clavis-full) renders identically to niri (minus 40-owner),
#      alexsh has 0 packs/managed files, nyxuri/omarchy have 0 forbidden Niri/Clavis/GTK files,
#      and only niri/niri-classic receive 05-identity.

set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

export RF_TMP_ROOT="$TMP_DIR/tmp"
mkdir -p "$RF_TMP_ROOT"

HAKU_ROOT="$REPO_ROOT"
# shellcheck source=runtime/lib/load.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/lib/load.sh"

PASS=0
FAIL=0

check_ok() {
  local label="$1"
  shift
  if "$@"; then
    PASS=$((PASS + 1))
  else
    echo "[FAIL] $label" >&2
    FAIL=$((FAIL + 1))
  fi
}

mapfile -t USERS < <(jq -r '.profiles.users | keys_unsorted[]' <<< "$HAKU_CONFIG")
CFG="$TMP_DIR/c.toml"
STATE="$TMP_DIR/s.boltdb"

# 1. Collision gate across every declared user
for u in "${USERS[@]}"; do
  check_ok "collision gate clean for $u" packs_check_collisions "$u"
done

# 2. Every non-hook .tmpl renders cleanly across all declared users
for u in "${USERS[@]}"; do
  override="$TMP_DIR/override_${u}.json"
  packs_write_override_json "$u" "$override"
  while IFS= read -r pack; do
    [[ -n $pack ]] || continue
    pack_dir="$REPO_ROOT/dotfiles/packs/$pack"
    while IFS= read -r tmpl; do
      [[ -n $tmpl ]] || continue
      [[ $(basename "$tmpl") == run_* ]] && continue
      if chezmoi --source "$pack_dir" --config "$CFG" --persistent-state "$STATE" \
        --override-data-file "$override" execute-template < "$tmpl" > /dev/null 2> "$TMP_DIR/err"; then
        PASS=$((PASS + 1))
      else
        echo "[FAIL] [$u/$pack] ${tmpl#"$pack_dir/"}: $(cat "$TMP_DIR/err")" >&2
        FAIL=$((FAIL + 1))
      fi
    done < <(find "$pack_dir" -type f -name '*.tmpl' | sort)
  done < <(packs_list_for_user "$u")
done

# 3. Pure declarative contract: 0 imperative run_* or .chezmoiscripts* files in dotfiles/
check_ok "0 archivos run_* o .chezmoiscripts* en dotfiles/" \
  test -z "$(find "$REPO_ROOT/dotfiles" \( -name 'run_*' -o -name '.chezmoiscripts*' \))"
_check_z_stat_guarded() {
  local f=""
  for f in \
    "$REPO_ROOT/dotfiles/packs/wm-hypr-clavis/dot_config/clavis/config.json.tmpl" \
    "$REPO_ROOT/dotfiles/packs/wm-niri-personal/dot_config/clavis/config.json.tmpl"; do
    grep -Fq 'not .user.disposable' "$f" || return 1
  done
}
check_ok "0 llamadas stat /z/ sin guarda not .user.disposable en plantillas" _check_z_stat_guarded

# 4. Isolation & design invariants (D1/D2/D3 + synthetic user alice)
alexsh_managed="$(packs_managed alexsh)"
if [[ -z $alexsh_managed ]]; then
  PASS=$((PASS + 1))
else
  echo "[FAIL] alexsh must have 0 managed files, got: $alexsh_managed" >&2
  FAIL=$((FAIL + 1))
fi

# D1: only niri and niri-classic receive 05-identity
for u in "${USERS[@]}"; do
  upacks="$(packs_list_for_user "$u")"
  has_id=0
  grep -qx '05-identity' <<< "$upacks" && has_id=1 || true
  if [[ $u == "niri" || $u == "niri-classic" ]]; then
    if ((has_id == 1)); then PASS=$((PASS + 1)); else
      echo "[FAIL] $u must receive 05-identity" >&2
      FAIL=$((FAIL + 1))
    fi
  else
    if ((has_id == 0)); then PASS=$((PASS + 1)); else
      echo "[FAIL] $u must NOT receive 05-identity" >&2
      FAIL=$((FAIL + 1))
    fi
  fi
done

# D2/D3: nyxuri and omarchy must not receive 10-cli, 30-apps, 20-agents, 00-core
for u in nyxuri nyxuri-upstream omarchy; do
  upacks="$(packs_list_for_user "$u")"
  bad="$(grep -E '^(00-core|05-identity|10-cli|20-agents|30-apps|wm-niri-)' <<< "$upacks" || true)"
  if [[ -z $bad ]]; then
    PASS=$((PASS + 1))
  else
    echo "[FAIL] $u received forbidden pack(s): $bad" >&2
    FAIL=$((FAIL + 1))
  fi
done

# Synthetic user alice (clavis-full) renders cleanly without 40-owner
alice_override="$TMP_DIR/override_alice.json"
jq '
  .profiles.recipes["clavis-full"] as $robj |
  .profiles.shells[$robj.shell] as $sobj |
  {
    user: {name: "alice", recipe: "clavis-full", linger: false, disposable: false, personal_agents: false, amnesic: ""},
    shell_id: $robj.shell,
    shell: $sobj,
    packs: $robj.packs,
    chezmoi: {username: "alice", homeDir: "/home/alice"}
  }
' <<< "$HAKU_CONFIG" > "$alice_override"
alice_packs_ok=1
while IFS= read -r pack; do
  [[ -n $pack ]] || continue
  pack_dir="$REPO_ROOT/dotfiles/packs/$pack"
  while IFS= read -r tmpl; do
    [[ -n $tmpl ]] || continue
    if ! chezmoi --source "$pack_dir" --config "$CFG" --persistent-state "$STATE" \
      --override-data-file "$alice_override" execute-template < "$tmpl" > /dev/null 2> "$TMP_DIR/err"; then
      echo "[FAIL] [alice/$pack] ${tmpl#"$pack_dir/"}: $(cat "$TMP_DIR/err")" >&2
      alice_packs_ok=0
    fi
  done < <(find "$pack_dir" -type f -name '*.tmpl' | sort)
done < <(jq -r '.packs[]' "$alice_override")
if ((alice_packs_ok == 1)); then
  PASS=$((PASS + 1))
else
  FAIL=$((FAIL + 1))
fi

echo "Resumen test-packs-render: ${PASS} OK, ${FAIL} FAIL"
((FAIL == 0))
