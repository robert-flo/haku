#!/usr/bin/env bash
# ==============================================================================
# kde-service-cache.sh (30-apps)
# Reconstruye el caché de servicios de KDE (ksycoca6) con XDG_MENU_PREFIX=arch-
# cuando cambia 40-xdg-menu.conf o arch-applications.menu. Requiere sesión o bus
# de usuario activo; fuera de sesión lo informa limpiamente sin fallar.
# ==============================================================================
set -Eeuo pipefail

_kde_cache_pack_dir() {
  if [[ -n ${SS_PACK_DIR:-} && -d ${SS_PACK_DIR} ]]; then
    printf '%s\n' "$SS_PACK_DIR"
  else
    (cd "$(dirname "${BASH_SOURCE[0]}")/../../../dotfiles/packs/30-apps" && pwd -P)
  fi
}

ss_module_run() {
  local mode="${1:-sync}"
  local target_home="${SS_HOME:-$HOME}"
  local target_user="${SS_USER:-${USER:-$(id -un)}}"
  local shell_type="${SS_SHELL_TYPE:-clavis}"

  if [[ $shell_type != "clavis" ]]; then
    return 0
  fi

  local kbuild_bin="${KDE_CACHE_BIN:-kbuildsycoca6}"
  local menu_file="${KDE_ARCH_MENU:-/etc/xdg/menus/arch-applications.menu}"

  if ! command -v "$kbuild_bin" > /dev/null 2>&1; then
    if [[ $mode == "sync" ]]; then
      printf '==> [session-sync] Omitiendo ksycoca (%s no está instalado).\n' "$kbuild_bin"
    fi
    return 0
  fi

  if [[ ! -f $menu_file ]]; then
    if [[ $mode == "sync" ]]; then
      printf '==> [session-sync] Omitiendo ksycoca (falta %s: archlinux-xdg-menu).\n' "$menu_file"
    fi
    return 0
  fi

  # kbuildsycoca6 requiere sesión de usuario activa o bus D-Bus (bajo sudo -u
  # sin sesión devuelve 255). En modo headless se reporta y difiere a
  # haku-session-sync.service al iniciar sesión gráfica.
  if [[ ${KDE_SERVICE_CACHE_FORCE:-0} != "1" ]] &&
    [[ ${SS_HAS_GRAPHICAL_SESSION:-false} != "true" ]] &&
    [[ ${SS_HAS_USER_SYSTEMD:-false} != "true" ]] &&
    [[ -z ${DBUS_SESSION_BUS_ADDRESS:-} ]]; then
    if [[ $mode == "sync" ]]; then
      printf '==> [session-sync] Omitiendo ksycoca para %s: sin sesión gráfica/bus activo (se sincronizará al iniciar sesión gráfica).\n' "$target_user"
    fi
    return 0
  fi

  local pack_dir="" env_conf="" state_dir="" stamp_file="" stamp=""
  pack_dir="$(_kde_cache_pack_dir)"
  env_conf="$pack_dir/dot_config/environment.d/40-xdg-menu.conf"
  state_dir="${SS_STATE_DIR:-${XDG_STATE_HOME:-$target_home/.local/state}/haku/session-sync}"
  stamp_file="$state_dir/30-apps--kde-service-cache.sha256"

  local -a payload=("menu:$(sha256sum "$menu_file" | awk '{print $1}')")
  if [[ -f $env_conf ]]; then
    payload+=("env:$(sha256sum "$env_conf" | awk '{print $1}')")
  fi
  stamp="$(printf '%s\n' "${payload[@]}" | sha256sum | awk '{print $1}')"

  if [[ -f $stamp_file ]] && [[ $(< "$stamp_file") == "$stamp" ]]; then
    return 0
  fi

  case "$mode" in
    check)
      return 1
      ;;
    dry-run)
      printf '==> [session-sync] [DRY-RUN] Reconstruiría ksycoca6 con XDG_MENU_PREFIX=arch- para %s.\n' "$target_user"
      return 0
      ;;
    sync)
      printf '==> [session-sync] Reconstruyendo ksycoca con XDG_MENU_PREFIX=arch- para %s...\n' "$target_user"
      local rc=0 err=""
      err="$(HOME="$target_home" XDG_CACHE_HOME="${XDG_CACHE_HOME:-$target_home/.cache}" XDG_MENU_PREFIX=arch- "$kbuild_bin" --noincremental 2>&1 > /dev/null)" || rc=$?
      if ((rc != 0)); then
        printf '==> [session-sync] Aviso: %s salió con código %d%s; ksycoca se reintentará en la próxima sesión gráfica.\n' \
          "$kbuild_bin" "$rc" "${err:+ ($err)}"
        return 0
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
