#!/usr/bin/env bash
# ==============================================================================
# spicetify-theme.sh (30-apps)
# Converge Spicetify (tema Sleek + adblock.js) respetando la instalación global
# compartida de Spotify (/opt/spotify) entre múltiples usuarios y garantizando
# idempotencia 100% en corridas consecutivas de haku session-sync.
# ==============================================================================
set -Eeuo pipefail

_spicetify_compute_stamp() {
  local target_home="$1"
  local config_file="$2"
  local applied_flag="$3"
  local f=""
  local -a payload=("applied=${applied_flag}")

  for f in \
    "$config_file" \
    "$target_home/.config/spicetify/Themes/Sleek/color.ini" \
    "$target_home/.config/spicetify/Themes/Sleek/user.css" \
    "$target_home/.config/spicetify/Extensions/adblock.js"; do
    if [[ -f $f ]]; then
      payload+=("$(basename "$f"):$(sha256sum "$f" | awk '{print $1}')")
    fi
  done
  printf '%s\n' "${payload[@]}" | sha256sum | awk '{print $1}'
}

ss_module_run() {
  local mode="${1:-sync}"
  local target_home="${SS_HOME:-$HOME}"
  local target_user="${SS_USER:-${USER:-$(id -un)}}"
  local config_file="$target_home/.config/spicetify/config-xpui.ini"
  local prefs_file="$target_home/.config/spotify/prefs"
  local spotify_dir="${SPOTIFY_DIR:-/opt/spotify}"

  if [[ ! -f $config_file ]]; then
    return 0
  fi

  if ! command -v spicetify > /dev/null 2>&1; then
    if [[ $mode == "sync" ]]; then
      printf '==> [session-sync] Aviso: spicetify no está instalado; omitiendo configuración.\n'
    fi
    return 0
  fi

  if [[ ! -d $spotify_dir ]]; then
    if [[ $mode == "sync" ]]; then
      printf '==> [session-sync] Aviso: %s no existe; omitiendo configuración de Spicetify.\n' "$spotify_dir"
    fi
    return 0
  fi

  spotify_applied() {
    local apps="$spotify_dir/Apps"
    [[ -z "$(find "$apps" -maxdepth 1 ! -type d -name '*.spa' -print -quit 2> /dev/null)" ]] &&
      [[ -n "$(find "$apps" -mindepth 1 -maxdepth 1 -type d -print -quit 2> /dev/null)" ]]
  }

  local has_backup=false
  if awk '/^\[Backup\]/{f=1; next} /^\[/{f=0} f && /^(version|with)[[:space:]]*=/{found=1} END{exit !found}' "$config_file"; then
    has_backup=true
  fi

  # Ya parcheado por otro usuario y este usuario no tiene backup propio: es «ya hecho».
  if [[ $has_backup == false ]] && spotify_applied; then
    if [[ $mode == "sync" ]]; then
      printf '==> [session-sync] Spotify (%s) ya está parcheado por Spicetify (otro usuario) y %s no tiene backup propio: no hay nada que hacer, no se toca el parche.\n' "$spotify_dir" "$target_user"
    fi
    return 0
  fi

  if [[ ! -w $spotify_dir || ! -w "$spotify_dir/Apps" ]] ||
    [[ -n "$(find "$spotify_dir/Apps" ! -writable -print -quit 2> /dev/null)" ]]; then
    if [[ $mode == "sync" ]]; then
      printf '==> [session-sync] Aviso: %s no es escribible; omitiendo Spicetify.\n' "$spotify_dir"
    fi
    return 0
  fi

  # Stamp gating applies when driven by haku session-sync (SS_STATE_DIR set).
  local use_stamp=false applied_now="false" pre_stamp=""
  if [[ -n ${SS_STATE_DIR:-} ]] && declare -F ss_stamp_matches > /dev/null 2>&1; then
    use_stamp=true
    spotify_applied && applied_now="true"
    pre_stamp="$(_spicetify_compute_stamp "$target_home" "$config_file" "$applied_now")"
    if [[ $applied_now == "true" ]] && ss_stamp_matches "30-apps" "spicetify-theme" "$pre_stamp"; then
      return 0
    fi
  fi

  if [[ $mode == "check" ]]; then
    if [[ $use_stamp == true ]]; then
      return 1
    fi
    spotify_applied && return 0 || return 1
  fi

  if [[ $mode == "dry-run" ]]; then
    printf '==> [session-sync] [DRY-RUN] Aplicaría configuración Spicetify para %s.\n' "$target_user"
    return 0
  fi

  if [[ ! -f $prefs_file ]]; then
    mkdir -p "$(dirname "$prefs_file")"
    touch "$prefs_file"
  fi

  if [[ $has_backup == true ]]; then
    printf '==> [session-sync] Aplicando tema y extensiones de Spicetify para %s...\n' "$target_user"
    if spotify_applied; then
      HOME="$target_home" spicetify apply
    else
      HOME="$target_home" spicetify apply || HOME="$target_home" spicetify backup apply
    fi
  else
    if ! grep -q '^app.last-launched-version=' "$prefs_file"; then
      local spotify_version=""
      spotify_version="$(timeout 10 "$spotify_dir/spotify" --version 2> /dev/null | sed -n 's/^Spotify version \([^,]*\),.*/\1/p' | head -n1)" || true
      if [[ -n $spotify_version ]]; then
        printf 'app.last-launched-version="%s"\n' "$spotify_version" >> "$prefs_file"
      fi
    fi
    printf '==> [session-sync] Creando backup y aplicando Spicetify para %s...\n' "$target_user"
    HOME="$target_home" spicetify backup apply
  fi

  if [[ $use_stamp == true ]]; then
    applied_now="false"
    spotify_applied && applied_now="true"
    local post_stamp=""
    post_stamp="$(_spicetify_compute_stamp "$target_home" "$config_file" "$applied_now")"
    ss_stamp_write "30-apps" "spicetify-theme" "$post_stamp"
  fi
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
