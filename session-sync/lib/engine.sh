#!/usr/bin/env bash
# Core discovery, stamp management, and execution engine for haku session-sync.

set -Eeuo pipefail

ss_modules_root() {
  printf '%s/session-sync/modules\n' "${HAKU_ROOT%/}"
}

ss_stamp_file() {
  local pack="$1"
  local module="$2"
  printf '%s/%s--%s.sha256\n' "${SS_STATE_DIR%/}" "$pack" "$module"
}

ss_stamp_matches() {
  local pack="$1"
  local module="$2"
  local expected="$3"
  local file=""
  file="$(ss_stamp_file "$pack" "$module")"
  [[ -f $file ]] && [[ $(< "$file") == "$expected" ]]
}

ss_stamp_write() {
  local pack="$1"
  local module="$2"
  local value="$3"
  local file="" tmp=""
  file="$(ss_stamp_file "$pack" "$module")"
  mkdir -p "${SS_STATE_DIR%/}"
  tmp="$(mktemp "${file}.tmp.XXXXXX")"
  printf '%s\n' "$value" > "$tmp"
  mv -f "$tmp" "$file"
}

# Prints canonical ordered module names (without .sh) available on disk for $pack.
ss_list_pack_modules() {
  local pack="$1"
  local pack_mod_dir="" mod="" file="" name=""
  local -a preferred=()
  local -a seen=()

  pack_mod_dir="$(ss_modules_root)/$pack"
  [[ -d $pack_mod_dir ]] || return 0

  case "$pack" in
    10-cli)
      preferred=(bat-theme-cache)
      ;;
    20-agents)
      preferred=(
        agent-mcps
        cursor-attribution
        agy-statusline
        cursor-statusline
        grok-statusline
        zaly-config
        monocode-provider
      )
      ;;
    30-apps)
      preferred=(
        splayer-desktop
        zen-containers
        zen-webapp-shortcuts
        browser-launchers
        hicolor-icons
        kde-service-cache
        pipewire-graphical-only
        vscode-seed
        spicetify-theme
      )
      ;;
    40-owner)
      preferred=(
        kaku-board-database
        kaku-board-sync-timer
      )
      ;;
    wm-niri-personal)
      preferred=(
        clavis-postinstall
        notification-daemon-mask
      )
      ;;
  esac

  for mod in "${preferred[@]}"; do
    if [[ -f "$pack_mod_dir/${mod}.sh" ]]; then
      printf '%s\n' "$mod"
      seen+=("$mod")
    fi
  done

  while IFS= read -r file; do
    [[ -n $file ]] || continue
    name="$(basename "$file" .sh)"
    local already=false s=""
    for s in "${seen[@]}"; do
      if [[ $s == "$name" ]]; then
        already=true
        break
      fi
    done
    if [[ $already == false ]]; then
      printf '%s\n' "$name"
    fi
  done < <(find "$pack_mod_dir" -maxdepth 1 -type f -name '*.sh' | LC_ALL=C sort)
}

ss_user_has_pack() {
  local wanted="$1"
  local p=""
  for p in "${SS_ACTIVE_PACKS[@]}"; do
    [[ $p == "$wanted" ]] && return 0
  done
  return 1
}

# Resolves selected "pack/module" pairs for the active user context and optional
# selectors (each selector may be <pack>, <module>, or <pack>/<module>).
ss_resolve_modules() {
  local -a selectors=("$@")
  local -a all_pairs=()
  local -a selected_pairs=()
  local pack="" mod="" sel="" pair="" matched=false

  for pack in "${SS_ACTIVE_PACKS[@]}"; do
    [[ -n $pack ]] || continue
    while IFS= read -r mod; do
      [[ -n $mod ]] || continue
      all_pairs+=("${pack}/${mod}")
    done < <(ss_list_pack_modules "$pack")
  done

  if ((${#selectors[@]} == 0)); then
    if ((${#all_pairs[@]} > 0)); then
      printf '%s\n' "${all_pairs[@]}"
    fi
    return 0
  fi

  for sel in "${selectors[@]}"; do
    [[ -n $sel ]] || continue
    matched=false

    if [[ $sel == */* ]]; then
      local sel_pack="${sel%%/*}"
      if ! ss_user_has_pack "$sel_pack"; then
        log_err "session-sync: el pack '${sel_pack}' no está habilitado para '${SS_USER}' en profiles.yaml."
        return 1
      fi
      for pair in "${all_pairs[@]}"; do
        if [[ $pair == "$sel" ]]; then
          selected_pairs+=("$pair")
          matched=true
        fi
      done
      if [[ $matched == false ]]; then
        log_err "session-sync: módulo '${sel}' no existe."
        return 1
      fi
      continue
    fi

    # Selector without slash: check if it names a known pack directory or user pack.
    if [[ -d "$(ss_modules_root)/$sel" || -d "${HAKU_ROOT%/}/dotfiles/packs/$sel" ]]; then
      if ! ss_user_has_pack "$sel"; then
        log_err "session-sync: el pack '${sel}' no está habilitado para '${SS_USER}' en profiles.yaml."
        return 1
      fi
      for pair in "${all_pairs[@]}"; do
        if [[ ${pair%%/*} == "$sel" ]]; then
          selected_pairs+=("$pair")
          matched=true
        fi
      done
      # Valid enabled pack with 0 session-sync modules (e.g. 00-core) is a clean no-op.
      continue
    fi

    # Otherwise match by module short name across user's active packs.
    for pair in "${all_pairs[@]}"; do
      if [[ ${pair#*/} == "$sel" ]]; then
        selected_pairs+=("$pair")
        matched=true
      fi
    done

    if [[ $matched == false ]]; then
      log_err "session-sync: selector '${sel}' no coincide con ningún pack o módulo habilitado para '${SS_USER}'."
      return 1
    fi
  done

  # Deduplicate while preserving canonical order from all_pairs.
  local candidate="" chosen=""
  for candidate in "${all_pairs[@]}"; do
    for chosen in "${selected_pairs[@]}"; do
      if [[ $candidate == "$chosen" ]]; then
        printf '%s\n' "$candidate"
        break
      fi
    done
  done
}

# Executes a single "pack/module" in an isolated subshell.
# Modes: sync | check | dry-run
# Return codes:
#   0 = success (or converged in check mode)
#   1 = drift detected in check mode (or module failure in sync mode)
ss_execute_one() {
  local pair="$1"
  local mode="$2"
  local pack="${pair%%/*}"
  local module="${pair#*/}"
  local script_path=""

  script_path="$(ss_modules_root)/${pack}/${module}.sh"
  if [[ ! -f $script_path ]]; then
    log_err "session-sync: falta el archivo del módulo ${script_path}."
    return 2
  fi

  (
    export HOME="$SS_HOME"
    export USER="$SS_USER"
    export LOGNAME="$SS_USER"
    export SS_PACK="$pack"
    export SS_MODULE="$module"
    export SS_PACK_DIR="${HAKU_ROOT%/}/dotfiles/packs/${pack}"
    # shellcheck disable=SC1090
    source "$script_path"
    ss_module_run "$mode"
  )
}

ss_run_selected() {
  local mode="$1"
  shift
  local -a pairs=("$@")
  local pair="" rc=0 pending=0 failures=0

  if ((${#pairs[@]} == 0)); then
    log_ok "[✓] session-sync (${mode}): sin módulos aplicables para '${SS_USER}'."
    return 0
  fi

  for pair in "${pairs[@]}"; do
    rc=0
    ss_execute_one "$pair" "$mode" || rc=$?
    case "$mode" in
      check)
        if ((rc == 0)); then
          log_ok "[✓] [check] ${pair}: convergente"
        elif ((rc == 1)); then
          log_info "[pendiente] ${pair}: requiere sincronización"
          pending=$((pending + 1))
        else
          log_err "[error] ${pair}: falló verificación (rc=${rc})"
          failures=$((failures + 1))
        fi
        ;;
      dry-run)
        if ((rc != 0)); then
          log_err "[error] ${pair}: falló simulación (rc=${rc})"
          failures=$((failures + 1))
        fi
        ;;
      sync)
        if ((rc != 0)); then
          log_err "[error] ${pair}: falló sincronización (rc=${rc})"
          failures=$((failures + 1))
        fi
        ;;
    esac
  done

  if ((failures > 0)); then
    return 1
  fi
  if [[ $mode == "check" ]] && ((pending > 0)); then
    return 1
  fi

  if [[ $mode == "check" ]]; then
    log_ok "[✓] session-sync: ${#pairs[@]} módulo(s) 100% convergentes para '${SS_USER}'."
  elif [[ $mode == "dry-run" ]]; then
    log_ok "[✓] session-sync (dry-run): ${#pairs[@]} módulo(s) evaluados para '${SS_USER}'."
  else
    log_ok "[✓] session-sync completado para '${SS_USER}' (${#pairs[@]} módulo(s))."
  fi
  return 0
}
