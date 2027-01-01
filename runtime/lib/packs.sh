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

packs_list_enabled_users() {
  config_profile_users enabled
}

packs_report_disabled_users() {
  local user="" account="" home="" usage=""
  for user in "$@"; do
    account="$(getent -s files passwd "$user")" || continue
    IFS=: read -r _ _ _ _ _ home _ <<< "$account"
    if [[ $home == "/home/$user" ]]; then
      usage="$(du -shx -- "$home" 2> /dev/null ||
        sudo -n du -shx -- "$home" 2> /dev/null || true)"
    else
      usage=""
    fi
    usage="${usage%%$'\t'*}"
    log_warn "Perfil deshabilitado presente: ${user} (${home}, ${usage:-uso no disponible})"
  done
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
        enabled: ($uobj.enabled == true),
        linger: ($uobj.linger // false),
        disposable: ($uobj.disposable // false),
        personal_agents: ($uobj.personal_agents // false),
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

# Fails when profiles.yaml names a pack whose directory is missing.
packs_require_declared_dirs() {
  local user="$1"
  local packs_root="" pack=""

  packs_user_declared "$user" || return 0
  packs_root="$(_packs_root_dir)"
  while IFS= read -r pack; do
    [[ -n $pack ]] || continue
    if [[ ! -d "$packs_root/$pack" ]]; then
      log_err "packs: el pack '${pack}' está declarado para '${user}' y no existe en ${packs_root}."
      return 1
    fi
  done < <(packs_list_for_user "$user")
}

# Writes the chezmoi --override-data-file JSON for a user.
packs_write_override_json() {
  local user="$1"
  local out_file="$2"
  packs_resolve_json "$user" | jq --arg u "$user" --arg home "/home/${user}" \
    '. + {chezmoi: {username: $u, homeDir: $home}}' > "$out_file"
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
  packs_require_declared_dirs "$user" || return 1
  packs_root="$(_packs_root_dir)"
  mapfile -t active_packs < <(packs_list_for_user "$user")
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

    local -a targets=()
    dummy_cfg="$(mktemp -u --suffix=.toml)"
    mapfile -t targets < <("$chezmoi" \
      --config "$dummy_cfg" \
      --persistent-state "$db" \
      state dump 2> /dev/null |
      jq -r '.entryState // {} | to_entries[] | select(.value.type == "file" or .value.type == "symlink") | .key' 2> /dev/null || true)

    if ((${#targets[@]} > 0)); then
      for target in "${targets[@]}"; do
        [[ -n $target ]] || continue
        case "$target" in
          "${HOME%/}/"*) rm -f -- "$target" ;;
        esac
      done
    elif [[ -d "$packs_root/$pack" ]]; then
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
  packs_require_declared_dirs "$user" || return 1
  mapfile -t active_packs < <(packs_list_for_user "$user")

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
    if [[ ${HAKU_PACKS_EXCLUDE_SCRIPTS:-false} == "true" ]]; then
      apply_args+=(--exclude scripts)
    fi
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
  local packs_root="" u="" recipe="" enabled="" shell_id="" prefix="" session="" flags="" packs_csv=""
  local -a users=() disabled=()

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

  printf '%-16s %-8s %-16s %-16s %-16s %-14s %s\n' \
    "USER" "ENABLED" "RECIPE" "SHELL" "SDDM_SESSION" "FLAGS" "PACKS (presentes en ${packs_root#"$HAKU_ROOT/"})"
  printf '%s\n' "--------------------------------------------------------------------------------------------------------------"

  for u in "${users[@]}"; do
    local j="" linger="" disp="" amn="" p="" mark=""
    local -a plist=() pdisp=()
    j="$(packs_resolve_json "$u")"
    enabled="$(jq -r '.user.enabled' <<< "$j")"
    [[ $enabled == "true" ]] || disabled+=("$u")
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

    printf '%-16s %-8s %-16s %-16s %-16s %-14s %s\n' \
      "$u" "$enabled" "$recipe" "${shell_id}(${prefix})" "$session" "$flags" "$packs_csv"
  done
  packs_report_disabled_users "${disabled[@]}"
}

# Internal: resolve active existing packs for $user, optionally narrowed to $only_pack.
_packs_resolve_selected() {
  local user="$1"
  local only_pack="${2:-}"
  local p="" found=false
  local -a all_packs=()

  packs_user_declared "$user" || {
    log_err "Usuario '${user}' no está declarado en profiles.yaml."
    return 1
  }
  packs_require_declared_dirs "$user" || return 1
  mapfile -t all_packs < <(packs_list_for_user "$user")
  if ((${#all_packs[@]} == 1)) && [[ -z ${all_packs[0]} ]]; then
    all_packs=()
  fi
  if [[ -z $only_pack ]]; then
    if ((${#all_packs[@]} == 0)); then
      return 0
    fi
    printf '%s\n' "${all_packs[@]}"
    return 0
  fi
  for p in "${all_packs[@]}"; do
    [[ -n $p ]] || continue
    if [[ $p == "$only_pack" ]]; then
      found=true
      break
    fi
  done
  if [[ $found != true ]]; then
    log_err "Pack '${only_pack}' no pertenece a los packs activos de '${user}'."
    return 1
  fi
  printf '%s\n' "$only_pack"
}

# Internal: run a chezmoi subcommand against a single pack with isolated state.
_packs_run_one() {
  local pack="$1"
  local override_file="$2"
  shift 2
  local packs_root="" state_dir="" chezmoi="" dummy_cfg=""

  packs_root="$(_packs_root_dir)"
  state_dir="$(_packs_state_dir)"
  chezmoi="$(_packs_chezmoi_bin)"
  dummy_cfg="$(mktemp -u --suffix=.toml)"

  "$chezmoi" \
    --source "$packs_root/$pack" \
    --config "$dummy_cfg" \
    --persistent-state "$state_dir/${pack}.boltdb" \
    --override-data-file "$override_file" \
    "$@"
}

# Shows chezmoi status across all selected packs for $user.
packs_status() {
  local user="$1"
  local only_pack="${2:-}"
  local tmp_dir="" override_file="" pack="" out="" line=""
  local -a selected=()

  mapfile -t selected < <(_packs_resolve_selected "$user" "$only_pack") || return 1
  ((${#selected[@]} > 0)) || return 0
  if ((${#selected[@]} == 1)) && [[ -z ${selected[0]} ]]; then
    return 0
  fi

  tmp_dir="$(mktemp -d)"
  override_file="$tmp_dir/override.json"
  packs_write_override_json "$user" "$override_file"

  local -a status_args=(--color=false status)
  if [[ ${HAKU_PACKS_EXCLUDE_SCRIPTS:-false} == "true" ]]; then
    status_args+=(--exclude scripts)
  fi

  for pack in "${selected[@]}"; do
    [[ -n $pack ]] || continue
    if ! out="$(_packs_run_one "$pack" "$override_file" "${status_args[@]}")"; then
      rm -rf "$tmp_dir"
      log_err "packs: chezmoi status falló en el pack '${pack}' para '${user}'."
      return 1
    fi
    while IFS= read -r line; do
      [[ -n $line ]] || continue
      printf '[%s] %s\n' "$pack" "$line"
    done <<< "$out"
  done

  rm -rf "$tmp_dir"
}

# Shows chezmoi diff across all selected packs for $user.
packs_diff() {
  local user="$1"
  local only_pack="${2:-}"
  local tmp_dir="" override_file="" pack="" out=""
  local -a selected=()

  mapfile -t selected < <(_packs_resolve_selected "$user" "$only_pack") || return 1
  ((${#selected[@]} > 0)) || return 0
  if ((${#selected[@]} == 1)) && [[ -z ${selected[0]} ]]; then
    return 0
  fi

  tmp_dir="$(mktemp -d)"
  override_file="$tmp_dir/override.json"
  packs_write_override_json "$user" "$override_file"

  for pack in "${selected[@]}"; do
    [[ -n $pack ]] || continue
    if ! out="$(_packs_run_one "$pack" "$override_file" diff)"; then
      rm -rf "$tmp_dir"
      log_err "packs: chezmoi diff falló en el pack '${pack}' para '${user}'."
      return 1
    fi
    if [[ -n $out ]]; then
      printf '=== [%s] ===\n%s\n' "$pack" "$out"
    fi
  done

  rm -rf "$tmp_dir"
}

# Lists existing files in $HOME that an apply would overwrite (M) or delete (D).
# Exits 0 when nothing would be lost, 1 when at least one file is at risk.
packs_lose() {
  local user="$1"
  local only_pack="${2:-}"
  local tmp_dir="" override_file="" pack="" out="" line="" col2="" path=""
  local found=0
  local -a selected=()

  mapfile -t selected < <(_packs_resolve_selected "$user" "$only_pack") || return 1
  ((${#selected[@]} > 0)) || return 0
  if ((${#selected[@]} == 1)) && [[ -z ${selected[0]} ]]; then
    return 0
  fi

  tmp_dir="$(mktemp -d)"
  override_file="$tmp_dir/override.json"
  packs_write_override_json "$user" "$override_file"

  local -a status_args=(--color=false status)
  if [[ ${HAKU_PACKS_EXCLUDE_SCRIPTS:-false} == "true" ]]; then
    status_args+=(--exclude scripts)
  fi

  for pack in "${selected[@]}"; do
    [[ -n $pack ]] || continue
    if ! out="$(_packs_run_one "$pack" "$override_file" "${status_args[@]}")"; then
      rm -rf "$tmp_dir"
      log_err "packs: chezmoi status falló en el pack '${pack}' para '${user}'."
      return 1
    fi
    while IFS= read -r line; do
      [[ -n $line ]] || continue
      col2="${line:1:1}"
      path="${line:3}"
      if [[ $col2 == "M" || $col2 == "D" ]]; then
        printf '[%s] %s\n' "$pack" "$path"
        found=1
      fi
    done <<< "$out"
  done

  rm -rf "$tmp_dir"
  ((found == 0))
}

# Lists chezmoi ignored paths across selected packs for $user.
packs_ignored() {
  local user="$1"
  local only_pack="${2:-}"
  local tmp_dir="" override_file="" pack="" out="" line=""
  local -a selected=()

  mapfile -t selected < <(_packs_resolve_selected "$user" "$only_pack") || return 1
  ((${#selected[@]} > 0)) || return 0
  if ((${#selected[@]} == 1)) && [[ -z ${selected[0]} ]]; then
    return 0
  fi

  tmp_dir="$(mktemp -d)"
  override_file="$tmp_dir/override.json"
  packs_write_override_json "$user" "$override_file"

  for pack in "${selected[@]}"; do
    [[ -n $pack ]] || continue
    if ! out="$(_packs_run_one "$pack" "$override_file" ignored | LC_ALL=C sort -u)"; then
      rm -rf "$tmp_dir"
      log_err "packs: chezmoi ignored falló en el pack '${pack}' para '${user}'."
      return 1
    fi
    while IFS= read -r line; do
      [[ -n $line ]] || continue
      printf '[%s] %s\n' "$pack" "$line"
    done <<< "$out"
  done

  rm -rf "$tmp_dir"
}

# Lists all managed files and symlinks across selected packs for $user.
packs_managed() {
  local user="$1"
  local only_pack="${2:-}"
  local tmp_dir="" override_file="" pack="" out="" line=""
  local -a selected=()

  mapfile -t selected < <(_packs_resolve_selected "$user" "$only_pack") || return 1
  ((${#selected[@]} > 0)) || return 0
  if ((${#selected[@]} == 1)) && [[ -z ${selected[0]} ]]; then
    return 0
  fi

  tmp_dir="$(mktemp -d)"
  override_file="$tmp_dir/override.json"
  packs_write_override_json "$user" "$override_file"

  for pack in "${selected[@]}"; do
    [[ -n $pack ]] || continue
    if ! out="$(_packs_run_one "$pack" "$override_file" managed --include=files,symlinks --path-style=relative | LC_ALL=C sort -u)"; then
      rm -rf "$tmp_dir"
      log_err "packs: chezmoi managed falló en el pack '${pack}' para '${user}'."
      return 1
    fi
    while IFS= read -r line; do
      [[ -n $line ]] || continue
      printf '[%s] %s\n' "$pack" "$line"
    done <<< "$out"
  done

  rm -rf "$tmp_dir"
}

# Applies selected packs only when packs_lose reports 0 files at risk.
packs_safe_apply() {
  local user="$1"
  local only_pack="${2:-}"
  local lose_out=""

  if ! lose_out="$(packs_lose "$user" "$only_pack")"; then
    printf '%s\n' "$lose_out" >&2
    log_err "packs safe: abortado porque hay archivos locales que se pisarían (usá 'make diff' o 'make apply')."
    return 1
  fi

  packs_apply_selected "$user" "$only_pack"
}

# Resets entryState for all run_onchange_* scripts across selected packs so the
# next chezmoi apply --force re-executes them.
packs_reset_onchange_state() {
  local user="$1"
  local only_pack="${2:-}"
  local tmp_dir="" override_file="" state_dir="" pack="" scripts="" script=""
  local -a selected=()

  mapfile -t selected < <(_packs_resolve_selected "$user" "$only_pack") || return 1
  ((${#selected[@]} > 0)) || return 0
  if ((${#selected[@]} == 1)) && [[ -z ${selected[0]} ]]; then
    return 0
  fi

  state_dir="$(_packs_state_dir)"
  tmp_dir="$(mktemp -d)"
  override_file="$tmp_dir/override.json"
  packs_write_override_json "$user" "$override_file"

  for pack in "${selected[@]}"; do
    [[ -n $pack ]] || continue
    if [[ ${DRY_RUN:-false} == "true" ]]; then
      log_info "[DRY-RUN] Limpiando entryState de scripts run_onchange_* en pack '${pack}' para ${user}"
      continue
    fi
    [[ -f "$state_dir/${pack}.boltdb" ]] || continue
    scripts="$(_packs_run_one "$pack" "$override_file" managed --include=scripts --path-style=absolute 2> /dev/null || true)"
    while IFS= read -r script; do
      [[ -n $script ]] || continue
      _packs_run_one "$pack" "$override_file" state delete --bucket=entryState --key="$script" > /dev/null 2>&1 || true
    done <<< "$scripts"
  done

  rm -rf "$tmp_dir"
}

# Applies either a single pack or all active packs for $user (always --force).
packs_apply_selected() {
  local user="$1"
  local only_pack="${2:-}"
  local tmp_dir="" override_file="" state_dir=""
  local -a apply_args=()

  if [[ -z $only_pack ]]; then
    packs_apply_user "$user"
    return $?
  fi

  _packs_resolve_selected "$user" "$only_pack" > /dev/null || return 1
  packs_check_collisions "$user" || return 1
  state_dir="$(_packs_state_dir)"
  [[ ${DRY_RUN:-false} == "true" ]] || mkdir -p "$state_dir"

  tmp_dir="$(mktemp -d)"
  override_file="$tmp_dir/override.json"
  packs_write_override_json "$user" "$override_file"

  apply_args=(apply --force)
  if [[ ${HAKU_PACKS_EXCLUDE_SCRIPTS:-false} == "true" ]]; then
    apply_args+=(--exclude scripts)
  fi
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    apply_args+=(--dry-run)
    log_info "[DRY-RUN] Aplicando pack '${only_pack}' para ${user}"
  else
    log_info "Aplicando pack '${only_pack}' para ${user}..."
  fi

  if ! _packs_run_one "$only_pack" "$override_file" "${apply_args[@]}"; then
    rm -rf "$tmp_dir"
    log_err "packs: falló chezmoi apply del pack '${only_pack}' para '${user}'."
    return 1
  fi

  rm -rf "$tmp_dir"
  log_ok "[✓] pack '${only_pack}' aplicado para '${user}'."
}

# Read-only morning board for $user against $source_dir (defaults to HAKU_ROOT).
packs_morning() {
  local user="$1"
  local source_dir="${2:-$HAKU_ROOT}"
  local remote="${GIT_REMOTE:-origin}"
  local branch="${BASE_BRANCH:-main}"
  local fetch_state="no" commit="unknown" origin_sha="unknown"
  local same="unknown" behind="unknown" ahead="unknown"
  local sudo_state="no" recipe="" shell_id="" packs_csv=""
  local status_all="" lose_lines="" script_lines="" line="" col2=""

  if git -C "$source_dir" rev-parse --git-dir > /dev/null 2>&1; then
    if [[ ${DRY_RUN:-false} != "true" ]] && git -C "$source_dir" fetch "$remote" "$branch" > /dev/null 2>&1; then
      fetch_state="yes"
    fi
    commit="$(git -C "$source_dir" rev-parse --short HEAD 2> /dev/null || echo unknown)"
    if git -C "$source_dir" rev-parse --verify "${remote}/${branch}" > /dev/null 2>&1; then
      origin_sha="$(git -C "$source_dir" rev-parse --short "${remote}/${branch}")"
      behind="$(git -C "$source_dir" rev-list --count "HEAD..${remote}/${branch}")"
      ahead="$(git -C "$source_dir" rev-list --count "${remote}/${branch}..HEAD")"
      [[ $commit == "$origin_sha" ]] && same="yes" || same="no"
    fi
  fi

  if [[ $EUID -eq 0 ]] || sudo -n true 2> /dev/null; then
    sudo_state="yes"
  fi

  if packs_user_declared "$user"; then
    local j=""
    local -a plist=()
    j="$(packs_resolve_json "$user")"
    recipe="$(jq -r '.user.recipe' <<< "$j")"
    shell_id="$(jq -r '.shell_id' <<< "$j")"
    mapfile -t plist < <(packs_list_for_user "$user")
    packs_csv="$(
      IFS=','
      printf '%s' "${plist[*]}"
    )"
  else
    recipe="(no declarado)"
    shell_id="-"
    packs_csv="(ninguno)"
  fi

  local status_rc=0
  status_all="$(packs_status "$user")" || status_rc=$?
  if ((status_rc != 0)); then
    log_err "packs_morning: falló packs_status para '${user}' (exit ${status_rc})."
    return "$status_rc"
  fi
  while IFS= read -r line; do
    [[ -n $line ]] || continue
    local body="${line#*\] }"
    col2="${body:1:1}"
    if [[ $col2 == "M" || $col2 == "D" ]]; then
      lose_lines+="${line}"$'\n'
    elif [[ $col2 == "R" ]]; then
      script_lines+="${line}"$'\n'
    fi
  done <<< "$status_all"

  printf 'source:  %s\n' "$source_dir"
  printf 'commit:  %s\n' "$commit"
  printf 'origin:  %s (%s/%s)\n' "$origin_sha" "$remote" "$branch"
  printf 'same:    %s (ahead: %s, behind: %s, fetch: %s)\n' "$same" "$ahead" "$behind" "$fetch_state"
  printf 'user:    %s (recipe: %s, shell: %s)\n' "$user" "$recipe" "$shell_id"
  printf 'packs:   %s\n' "${packs_csv:-(ninguno)}"
  printf 'sudo:    %s\n' "$sudo_state"
  printf 'lose:\n'
  if [[ -n $lose_lines ]]; then
    printf '%s' "$lose_lines" | sed 's/^/  /'
  else
    printf '  (ninguno)\n'
  fi
  printf 'scripts:\n'
  if [[ -n $script_lines ]]; then
    printf '%s' "$script_lines" | sed 's/^/  /'
  else
    printf '  (ninguno)\n'
  fi
}
