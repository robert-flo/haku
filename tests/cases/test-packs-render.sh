#!/usr/bin/env bash
# Exhaustive contract test for dotfiles/packs/:
#   1. Every non-hook .tmpl renders cleanly for every declared user that includes its pack.
#   2. Every run_* hook renders cleanly, passes bash -n, and has no missing sourceDir paths.
#   3. Zero destination collisions (comm -12) across all 10 declared users.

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
  done < <(packs_list_for_user --existing "$u")
done

# 3. Every run_* hook renders cleanly, passes bash -n, and resolves sourceDir paths
packs_write_override_json niri "$TMP_DIR/override_niri.json"
for hook in "$REPO_ROOT"/dotfiles/packs/*/run_*; do
  [[ -f $hook ]] || continue
  pack_dir="$(dirname "$hook")"
  pack_name="$(basename "$pack_dir")"
  hook_name="$(basename "$hook")"
  rendered="$TMP_DIR/rendered_${pack_name}_${hook_name}"

  if [[ $hook == *.tmpl ]]; then
    if ! chezmoi --source "$pack_dir" --config "$CFG" --persistent-state "$STATE" \
      --override-data-file "$TMP_DIR/override_niri.json" execute-template < "$hook" > "$rendered" 2> "$TMP_DIR/err"; then
      echo "[FAIL] [hook-tmpl] $pack_name/$hook_name: $(cat "$TMP_DIR/err")" >&2
      FAIL=$((FAIL + 1))
      continue
    fi
  else
    cp "$hook" "$rendered"
  fi

  if ! bash -n "$rendered" 2> "$TMP_DIR/err"; then
    echo "[FAIL] [hook-syntax] $pack_name/$hook_name: $(cat "$TMP_DIR/err")" >&2
    FAIL=$((FAIL + 1))
    continue
  fi

  has_missing=0
  while IFS= read -r rel; do
    [[ -n $rel ]] || continue
    if [[ ! -e "$pack_dir/$rel" ]]; then
      echo "[FAIL] [hook-path] $pack_name/$hook_name missing $rel" >&2
      has_missing=1
    fi
  done < <(grep -oE "${pack_dir}/[A-Za-z0-9_./-]+" "$rendered" | sed "s|^${pack_dir}/||" | sort -u || true)

  if ((has_missing == 0)); then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
  fi
done

echo "Resumen test-packs-render: ${PASS} OK, ${FAIL} FAIL"
((FAIL == 0))
