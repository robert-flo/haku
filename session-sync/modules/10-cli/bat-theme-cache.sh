#!/usr/bin/env bash
# Rebuilds bat's binary theme cache only when managed/user .tmTheme files or
# the bat version change.

set -Eeuo pipefail

_bat_compute_stamp() {
  local bat_bin="$1"
  local cfg_themes="$2"
  local pack_themes="$3"
  local ver="" file=""
  local -a payload=()

  ver="$("$bat_bin" --version 2> /dev/null | head -n 1 || true)"
  payload+=("bat=${ver}")

  if [[ -d $cfg_themes ]]; then
    while IFS= read -r file; do
      [[ -n $file ]] || continue
      payload+=("user:$(basename "$file"):$(sha256sum "$file" | awk '{print $1}')")
    done < <(find "$cfg_themes" -maxdepth 1 -type f -name '*.tmTheme' | LC_ALL=C sort)
  elif [[ -d $pack_themes ]]; then
    while IFS= read -r file; do
      [[ -n $file ]] || continue
      payload+=("pack:$(basename "$file"):$(sha256sum "$file" | awk '{print $1}')")
    done < <(find "$pack_themes" -maxdepth 1 -type f -name '*.tmTheme' | LC_ALL=C sort)
  fi

  printf '%s\n' "${payload[@]}" | sha256sum | awk '{print $1}'
}

ss_module_run() {
  local mode="${1:-sync}"
  local bat_bin="${BAT_BIN:-bat}"
  local target_home="${SS_HOME:-$HOME}"
  local target_user="${SS_USER:-${USER:-$(id -un)}}"
  local cfg_home="${XDG_CONFIG_HOME:-$target_home/.config}"
  local cache_home="${XDG_CACHE_HOME:-$target_home/.cache}"
  local cfg_themes="$cfg_home/bat/themes"
  local pack_themes="${SS_PACK_DIR:-}/dot_config/bat/themes"
  local cache_file="$cache_home/bat/themes.bin"
  local stamp=""

  if ! command -v "$bat_bin" > /dev/null 2>&1; then
    return 0
  fi

  # If neither user nor pack themes exist, nothing to cache.
  if [[ ! -d $cfg_themes && ! -d $pack_themes ]]; then
    return 0
  fi

  stamp="$(_bat_compute_stamp "$bat_bin" "$cfg_themes" "$pack_themes")"

  if [[ -f $cache_file ]] && ss_stamp_matches "10-cli" "bat-theme-cache" "$stamp"; then
    return 0
  fi

  case "$mode" in
    check)
      return 1
      ;;
    dry-run)
      printf '==> [session-sync] [DRY-RUN] Reconstruiría caché de temas de bat para %s.\n' "$target_user"
      return 0
      ;;
    sync)
      printf '==> [session-sync] Reconstruyendo caché de temas de bat para %s...\n' "$target_user"
      HOME="$target_home" \
        XDG_CONFIG_HOME="$cfg_home" \
        XDG_CACHE_HOME="$cache_home" \
        "$bat_bin" cache --build > /dev/null
      ss_stamp_write "10-cli" "bat-theme-cache" "$stamp"
      ;;
  esac
}
