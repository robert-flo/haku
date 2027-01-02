#!/usr/bin/env bash
# ==============================================================================
# splayer-desktop.sh (30-apps)
# Mantiene un override local de top.imsyy.splayer_next.desktop en ~/.local/share
# únicamente mientras el paquete upstream traiga Icon=splayer-next (minúsculas)
# o Exec=/usr/local/bin/splayer-next. Idempotente (mismo inode si no cambia).
# ==============================================================================
set -Eeuo pipefail

ss_module_run() {
  local mode="${1:-sync}"
  local target_home="${SS_HOME:-$HOME}"
  local src="${SPLAYER_DESKTOP_SRC:-/usr/share/applications/top.imsyy.splayer_next.desktop}"
  local dest="${SPLAYER_DESKTOP_DEST:-${XDG_DATA_HOME:-$target_home/.local/share}/applications/top.imsyy.splayer_next.desktop}"
  local marker='# haku: icono SPlayer-Next y Exec en /usr/bin'
  local have_ours=false want_override=false corrected=""

  if [[ -f $dest ]] && grep -qxF "$marker" "$dest"; then
    have_ours=true
  fi

  if [[ -f $src ]]; then
    corrected="$(awk -v marker="$marker" '
      /^Icon=splayer-next$/ { print "Icon=SPlayer-Next"; changed = 1; next }
      /^Exec=\/usr\/local\/bin\/splayer-next( |$)/ {
        sub("/usr/local/bin/splayer-next", "/usr/bin/splayer-next")
        print
        changed = 1
        next
      }
      { print }
      END { if (changed) print marker }
    ' "$src")"
    if grep -qxF "$marker" <<< "$corrected"; then
      want_override=true
    fi
  fi

  if [[ $mode == "check" ]]; then
    if [[ $want_override == false ]]; then
      [[ $have_ours == true ]] && return 1 || return 0
    fi
    if [[ -f $dest ]] && [[ $(< "$dest") == "$corrected" ]]; then
      return 0
    fi
    return 1
  fi

  if [[ $mode == "dry-run" ]]; then
    printf '==> [session-sync] [DRY-RUN] Evaluaría override splayer-desktop en %s.\n' "$dest"
    return 0
  fi

  if [[ $want_override == false ]]; then
    if [[ $have_ours == true ]]; then
      rm -f "$dest"
    fi
    return 0
  fi

  mkdir -p "$(dirname "$dest")"
  local tmp=""
  tmp="$(mktemp "$(dirname "$dest")/splayer-desktop.XXXXXX")"
  printf '%s\n' "$corrected" > "$tmp"
  if [[ -f $dest ]] && cmp -s "$tmp" "$dest"; then
    rm -f "$tmp"
  else
    mv "$tmp" "$dest"
    printf '==> [session-sync] %s\n' "$dest"
  fi
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
