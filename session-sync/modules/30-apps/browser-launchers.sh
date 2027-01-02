#!/usr/bin/env bash
# ==============================================================================
# browser-launchers.sh (30-apps)
# Refresca la caché de .desktop y recarga Clavis únicamente cuando cambian el
# manifiesto browser-launchers.json o los overlays de navegadores instalados.
# ==============================================================================
set -Eeuo pipefail

_browser_launchers_pack_dir() {
  if [[ -n ${SS_PACK_DIR:-} && -d ${SS_PACK_DIR} ]]; then
    printf '%s\n' "$SS_PACK_DIR"
  else
    (cd "$(dirname "${BASH_SOURCE[0]}")/../../../dotfiles/packs/30-apps" && pwd -P)
  fi
}

_browser_launchers_stamp() {
  local manifest="$1"
  local desktop_dir="$2"
  local f=""
  local -a payload=()

  if [[ -f $manifest ]]; then
    payload+=("manifest:$(sha256sum "$manifest" | awk '{print $1}')")
  fi
  if [[ -d $desktop_dir ]]; then
    while IFS= read -r f; do
      [[ -n $f ]] || continue
      payload+=("desktop:$(basename "$f"):$(sha256sum "$f" | awk '{print $1}')")
    done < <(find "$desktop_dir" -maxdepth 1 -type f -name '*.desktop' | LC_ALL=C sort)
  fi
  printf '%s\n' "${payload[@]}" | sha256sum | awk '{print $1}'
}

ss_module_run() {
  local mode="${1:-sync}"
  local target_home="${SS_HOME:-$HOME}"
  local shell_type="${SS_SHELL_TYPE:-clavis}"

  if [[ $shell_type != "clavis" ]]; then
    if [[ $mode == "sync" ]]; then
      printf '==> [browser-launchers] Shell %s: sin overrides de etiquetas; omitiendo.\n' "$shell_type"
    fi
    return 0
  fi

  local pack_dir="" manifest="" desktop_dir="" stamp="" state_dir="" stamp_file=""
  pack_dir="$(_browser_launchers_pack_dir)"
  manifest="$pack_dir/.chezmoidata/browser-launchers.json"
  desktop_dir="${XDG_DATA_HOME:-$target_home/.local/share}/applications"
  state_dir="${SS_STATE_DIR:-${XDG_STATE_HOME:-$target_home/.local/state}/haku/session-sync}"
  stamp_file="$state_dir/30-apps--browser-launchers.sha256"
  stamp="$(_browser_launchers_stamp "$manifest" "$desktop_dir")"

  if [[ -f $stamp_file ]] && [[ $(< "$stamp_file") == "$stamp" ]]; then
    return 0
  fi

  case "$mode" in
    check)
      return 1
      ;;
    dry-run)
      printf '==> [browser-launchers] [DRY-RUN] Refrescaría caché de lanzadores en %s.\n' "$desktop_dir"
      return 0
      ;;
    sync)
      if [[ -d $desktop_dir ]] && command -v update-desktop-database > /dev/null 2>&1; then
        update-desktop-database "$desktop_dir" 2> /dev/null || true
        printf '==> [browser-launchers] update-desktop-database en %s.\n' "$desktop_dir"
      fi

      local systemctl_bin="${BROWSER_LAUNCHERS_SYSTEMCTL:-systemctl}"
      if command -v "$systemctl_bin" > /dev/null 2>&1 &&
        "$systemctl_bin" --user is-active --quiet clavis-shell.service 2> /dev/null; then
        "$systemctl_bin" --user restart clavis-shell.service
        printf '==> [browser-launchers] clavis-shell.service reiniciado.\n'
      elif [[ -n ${WAYLAND_DISPLAY:-}${DISPLAY:-} ]] && command -v qs > /dev/null 2>&1; then
        qs -c clavis -n
        printf '==> [browser-launchers] Clavis recargado con qs.\n'
      else
        printf '==> [browser-launchers] Sin sesión gráfica ni clavis-shell activo; omitiendo recarga de Clavis.\n'
      fi

      mkdir -p "$state_dir"
      local tmp=""
      tmp="$(mktemp "${stamp_file}.tmp.XXXXXX")"
      printf '%s\n' "$stamp" > "$tmp"
      mv -f "$tmp" "$stamp_file"
      ;;
  esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
