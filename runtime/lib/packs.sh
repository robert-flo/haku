#!/usr/bin/env bash
# Modular user dotfile packs engine backed by native chezmoi (--source,
# --persistent-state, --override-data-file) and driven by profiles.yaml.

set -Eeuo pipefail

_packs_root_dir() {
  local rel=""
  if [[ -n ${HAKU_PACKS_DIR:-} ]]; then
    printf '%s\n' "$HAKU_PACKS_DIR"
    return 0
  fi
  rel="$(jq -r '.profiles.packs_dir // "dotfiles/packs"' <<< "$HAKU_CONFIG")"
  if [[ $rel == /* ]]; then
    printf '%s\n' "$rel"
  else
    printf '%s/%s\n' "${HAKU_ROOT%/}" "$rel"
  fi
}

_packs_state_dir() {
  if [[ -n ${HAKU_PACKS_STATE_DIR:-} ]]; then
    printf '%s\n' "$HAKU_PACKS_STATE_DIR"
  else
    printf '%s/.local/state/haku/packs\n' "${HOME:?HOME must be set}"
  fi
}

_packs_chezmoi_bin() {
  printf '%s\n' "${CHEZMOI_BIN:-${CHEZMOI_EXECUTABLE:-chezmoi}}"
}

# Returns 0 when user is declared in profiles.yaml, 1 otherwise.
packs_user_declared() {
  local user="$1"
  jq -e --arg u "$user" '.profiles.users | has($u)' <<< "$HAKU_CONFIG" > /dev/null 2>&1
}

# Prints resolved JSON object for a declared user:
# {user, recipe, shell_id, shell, packs, linger, disposable, amnesic}
packs_resolve_json() {
  local user="$1"
  jq -e --arg u "$user" '
    (.profiles.users[$u] // error("unknown user: " + $u)) as $uobj |
    (.profiles.recipes[$uobj.recipe] // error("unknown recipe: " + $uobj.recipe)) as $robj |
    (.profiles.shells[$robj.shell] // error("unknown shell: " + $robj.shell)) as $sobj |
    {
      user: {
        name: $u,
        recipe: $uobj.recipe,
        linger: ($uobj.linger // false),
        disposable: ($uobj.disposable // false),
        amnesic: ($uobj.amnesic // "")
      },
      shell_id: $robj.shell,
      shell: $sobj,
      packs: (($robj.packs // []) + ($uobj.extra_packs // []))
    }
  ' <<< "$HAKU_CONFIG"
}

# Prints one pack name per line for a user.
# If --existing is passed, only prints packs whose directory exists on disk.
packs_list_for_user() {
  local only_existing=false
  if [[ ${1:-} == "--existing" ]]; then
    only_existing=true
    shift
  fi
  local user="$1"
  local packs_root="" pack=""

  packs_user_declared "$user" || return 0
  packs_root="$(_packs_root_dir)"

  while IFS= read -r pack; do
    [[ -n $pack ]] || continue
    if [[ $only_existing == true && ! -d "$packs_root/$pack" ]]; then
      continue
    fi
    printf '%s\n' "$pack"
  done < <(packs_resolve_json "$user" | jq -r '.packs[]')
}

# Writes the chezmoi --override-data-file JSON for a user.
packs_write_override_json() {
  local user="$1"
  local out_file="$2"
  packs_resolve_json "$user" > "$out_file"
}

# Internal: list managed destination paths for a pack source dir.
_packs_managed_paths() {
  local pack_dir="$1"
  local override_file="$2"
  local chezmoi="" dummy_cfg="" dummy_state=""

  chezmoi="$(_packs_chezmoi_bin)"
  dummy_cfg="$(mktemp -u --suffix=.toml)"
  dummy_state="$(mktemp -u --suffix=.boltdb)"

  "$chezmoi" \
    --source "$pack_dir" \
    --config "$dummy_cfg" \
    --persistent-state "$dummy_state" \
    --override-data-file "$override_file" \
    managed --include=files,symlinks --path-style=relative | LC_ALL=C sort -u
}

# Verifies that no two active packs for $user (nor optional $extra_source_dir)
# manage the same destination path. Aborts with exit 1 on any collision.
packs_check_collisions() {
  local user="$1"
  local extra_source_dir="${2:-}"
  local packs_root="" tmp_dir="" override_file="" pack=""
  local -a active_packs=()
  local -a list_files=()
  local -a list_names=()
  local i=0 j=0 overlap="" had_collision=false

  packs_user_declared "$user" || return 0
  packs_root="$(_packs_root_dir)"
  mapfile -t active_packs < <(packs_list_for_user --existing "$user")
  if ((${#active_packs[@]} == 0)); then
    return 0
  fi

  tmp_dir="$(mktemp -d)"
  override_file="$tmp_dir/override.json"
  packs_write_override_json "$user" "$override_file"

  for pack in "${active_packs[@]}"; do
    local lf="$tmp_dir/pack_${pack}.list"
    if ! _packs_managed_paths "$packs_root/$pack" "$override_file" > "$lf"; then
      rm -rf "$tmp_dir"
      log_err "packs: no se pudo listar destinos del pack '${pack}'."
      return 1
    fi
    list_files+=("$lf")
    list_names+=("pack:${pack}")
  done

  if [[ -n $extra_source_dir && -d $extra_source_dir ]]; then
    local ef="$tmp_dir/extra.list"
    local chezmoi=""
    chezmoi="$(_packs_chezmoi_bin)"
    if ! "$chezmoi" managed --source "$extra_source_dir" \
      --include=files,symlinks --path-style=relative | LC_ALL=C sort -u > "$ef"; then
      rm -rf "$tmp_dir"
      log_err "packs: no se pudo listar destinos de '${extra_source_dir}'."
      return 1
    fi
    list_files+=("$ef")
    list_names+=("source:${extra_source_dir}")
  fi

  for ((i = 0; i < ${#list_files[@]}; i++)); do
    for ((j = i + 1; j < ${#list_files[@]}; j++)); do
      overlap="$(LC_ALL=C comm -12 "${list_files[$i]}" "${list_files[$j]}")"
      if [[ -n $overlap ]]; then
        local _line=""
        had_collision=true
        log_err "Colisión de destinos entre ${list_names[$i]} y ${list_names[$j]}:"
        while IFS= read -r _line; do
          printf '  %s\n' "$_line" >&2
        done <<< "$overlap"
      fi
    done
  done

  rm -rf "$tmp_dir"
  if [[ $had_collision == true ]]; then
    return 1
  fi
  return 0
}

# Removes files managed by packs whose state DB exists in $state_dir but that
# are no longer listed in the user's active profile.
_packs_purge_orphans() {
  local user="$1"
  local state_dir="$2"
  local packs_root="$3"
  local override_file="$4"
  shift 4
  local -a active_packs=("$@")
  local db="" pack="" active="" is_active=false
  local chezmoi="" dummy_cfg="" target=""

  [[ -d $state_dir ]] || return 0
  chezmoi="$(_packs_chezmoi_bin)"

  shopt -s nullglob
  for db in "$state_dir"/*.boltdb; do
    pack="$(basename "$db" .boltdb)"
    is_active=false
    for active in "${active_packs[@]}"; do
      [[ $active == "$pack" ]] && is_active=true && break
    done
    [[ $is_active == false ]] || continue

    log_change "[CAMBIO] Purgando pack huérfano '${pack}' para ${user}..."
    CHANGES=$((CHANGES + 1))
    if [[ ${DRY_RUN:-false} == "true" ]]; then
      log_info "[DRY-RUN] Purgaría destinos gestionados por pack '${pack}' y borraría ${db}"
      continue
    fi

    if [[ -d "$packs_root/$pack" ]]; then
      dummy_cfg="$(mktemp -u --suffix=.toml)"
      while IFS= read -r target; do
        [[ -n $target ]] || continue
        rm -f -- "${HOME}/${target}"
      done < <("$chezmoi" \
        --source "$packs_root/$pack" \
        --config "$dummy_cfg" \
        --persistent-state "$db" \
        --override-data-file "$override_file" \
        managed --include=files,symlinks --path-style=relative 2> /dev/null || true)
    fi
    rm -f -- "$db"
  done
  shopt -u nullglob
}

# Applies all existing packs declared for $user (collision check + orphan purge
# + per-pack chezmoi apply --force).
packs_apply_user() {
  local user="$1"
  local extra_source_dir="${2:-}"
  local packs_root="" state_dir="" tmp_dir="" override_file="" pack=""
  local chezmoi="" dummy_cfg=""
  local -a active_packs=()
  local -a apply_args=()

  if ! packs_user_declared "$user"; then
    log_ok "[✓] usuario '${user}' no declarado en profiles.yaml; omitiendo packs."
    return 0
  fi

  packs_root="$(_packs_root_dir)"
  state_dir="$(_packs_state_dir)"
  mapfile -t active_packs < <(packs_list_for_user --existing "$user")

  packs_check_collisions "$user" "$extra_source_dir" || return 1

  tmp_dir="$(mktemp -d)"
  override_file="$tmp_dir/override.json"
  packs_write_override_json "$user" "$override_file"

  _packs_purge_orphans "$user" "$state_dir" "$packs_root" "$override_file" "${active_packs[@]}"

  if ((${#active_packs[@]} == 0)); then
    rm -rf "$tmp_dir"
    log_ok "[✓] sin packs físicos activos en ${packs_root} para '${user}'."
    return 0
  fi

  chezmoi="$(_packs_chezmoi_bin)"
  [[ ${DRY_RUN:-false} == "true" ]] || mkdir -p "$state_dir"

  for pack in "${active_packs[@]}"; do
    dummy_cfg="$(mktemp -u --suffix=.toml)"
    apply_args=(
      --source "$packs_root/$pack"
      --config "$dummy_cfg"
      --persistent-state "$state_dir/${pack}.boltdb"
      --override-data-file "$override_file"
      apply --force
    )
    if [[ ${DRY_RUN:-false} == "true" ]]; then
      apply_args+=(--dry-run)
      log_info "[DRY-RUN] Aplicando pack '${pack}' para ${user}"
    else
      log_info "Aplicando pack '${pack}' para ${user}..."
    fi
    if ! "$chezmoi" "${apply_args[@]}"; then
      rm -rf "$tmp_dir"
      log_err "packs: falló chezmoi apply del pack '${pack}' para '${user}'."
      return 1
    fi
  done

  rm -rf "$tmp_dir"
  log_ok "[✓] packs aplicados para '${user}': ${active_packs[*]}"
}

# Prints a human-readable summary table for one user or all declared users.
packs_show() {
  local target="${1:-all}"
  local packs_root="" u="" recipe="" shell_id="" prefix="" session="" flags="" packs_csv=""
  local -a users=()

  packs_root="$(_packs_root_dir)"
  if [[ $target == "all" ]]; then
    mapfile -t users < <(jq -r '.profiles.users | keys_unsorted[]' <<< "$HAKU_CONFIG")
  else
    if ! packs_user_declared "$target"; then
      log_err "Usuario '${target}' no está declarado en profiles.yaml."
      return 1
    fi
    users=("$target")
  fi

  printf '%-16s %-16s %-16s %-16s %-14s %s\n' \
    "USER" "RECIPE" "SHELL" "SDDM_SESSION" "FLAGS" "PACKS (presentes en ${packs_root#"$HAKU_ROOT/"})"
  printf '%s\n' "--------------------------------------------------------------------------------------------------------------"

  for u in "${users[@]}"; do
    local j="" linger="" disp="" amn="" p="" mark=""
    local -a plist=() pdisp=()
    j="$(packs_resolve_json "$u")"
    recipe="$(jq -r '.user.recipe' <<< "$j")"
    shell_id="$(jq -r '.shell_id' <<< "$j")"
    prefix="$(jq -r '.shell.prefix' <<< "$j")"
    session="$(jq -r '.shell.sddm_session' <<< "$j")"
    linger="$(jq -r '.user.linger' <<< "$j")"
    disp="$(jq -r '.user.disposable' <<< "$j")"
    amn="$(jq -r '.user.amnesic' <<< "$j")"

    flags=""
    [[ $linger == "true" ]] && flags="${flags:+$flags,}linger"
    [[ $disp == "true" ]] && flags="${flags:+$flags,}disp"
    [[ -n $amn ]] && flags="${flags:+$flags,}amn:${amn}"
    [[ -n $flags ]] || flags="-"

    mapfile -t plist < <(jq -r '.packs[]' <<< "$j")
    pdisp=()
    for p in "${plist[@]}"; do
      if [[ -d "$packs_root/$p" ]]; then
        mark="${p}[✓]"
      else
        mark="${p}[·]"
      fi
      pdisp+=("$mark")
    done
    if ((${#pdisp[@]} == 0)); then
      packs_csv="(externo)"
    else
      packs_csv="$(
        IFS=','
        printf '%s' "${pdisp[*]}"
      )"
    fi

    printf '%-16s %-16s %-16s %-16s %-14s %s\n' \
      "$u" "$recipe" "${shell_id}(${prefix})" "$session" "$flags" "$packs_csv"
  done
}
