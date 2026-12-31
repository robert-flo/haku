#!/usr/bin/env bash
# Stage 1.35: system-level convergence decoupled from rf-dotfiles (Bloque 1).
# Owns /etc/gai.conf (IPv4 preference), [linuxmobile] pacman repo,
# /etc/environment.d/{10-default-browser,90-kaku-board,99-t3code}.conf,
# /etc/hosts t3code block, /etc/gitconfig safe.directory, /usr/local/bin
# helpers (yt-*, omarchy-personal-update, rf-night-shutdown, rf-gsr-block),
# pacman spicetify hook, systemd units/timers, docker/tailscaled/greetd,
# /.Trash-<uid>, and assets/packages.json sync.

set -Eeuo pipefail

_sysex_root() {
  printf '%s' "${SYSTEM_EXTRAS_ROOT:-}"
}

_sysex_run_root() {
  if [[ -n ${_sysex_mock_root_bypass:-} || -n ${SYSTEM_EXTRAS_ROOT:-} ]]; then
    "$@"
  else
    as_root "$@"
  fi
}

_sysex_install_file() {
  local src="$1" dst="$2" mode="$3"
  if [[ -f $dst ]] && cmp -s "$src" "$dst"; then
    return 0
  fi
  log_change "[CAMBIO] Instalando ${dst}..."
  CHANGES=$((CHANGES + 1))
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    return 0
  fi
  _sysex_run_root install -Dm"$mode" "$src" "$dst"
}

_sysex_write_file() {
  local dst="$1" mode="$2" content="$3"
  local tmp=""
  tmp="$(mktemp)"
  printf '%s\n' "$content" > "$tmp"
  if [[ -f $dst ]] && cmp -s "$tmp" "$dst"; then
    rm -f "$tmp"
    return 0
  fi
  log_change "[CAMBIO] Actualizando ${dst}..."
  CHANGES=$((CHANGES + 1))
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    rm -f "$tmp"
    return 0
  fi
  _sysex_run_root install -Dm"$mode" "$tmp" "$dst"
  rm -f "$tmp"
}

_sysex_ipv4_prefer() {
  local root="" conf="" line="" pattern="" tmp=""
  root="$(_sysex_root)"
  conf="${root}/etc/gai.conf"
  line='precedence ::ffff:0:0/96  100'
  pattern='^[[:space:]]*precedence[[:space:]]+::ffff:0:0/96[[:space:]]+100([[:space:]]|$)'

  if [[ -f $conf ]] && grep -Eq "$pattern" "$conf"; then
    log_ok "[✓] ${conf} ya prefiere IPv4."
    return 0
  fi

  log_change "[CAMBIO] Activando preferencia IPv4 en ${conf}..."
  CHANGES=$((CHANGES + 1))
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    return 0
  fi

  tmp="$(mktemp)"
  if [[ -f $conf ]]; then
    cat "$conf" > "$tmp"
  fi
  printf '%s\n' "$line" >> "$tmp"
  _sysex_run_root install -Dm644 "$tmp" "$conf"
  rm -f "$tmp"
}

_sysex_linuxmobile_repo() {
  local root="" conf="" mirror="" server="" tmp=""
  root="$(_sysex_root)"
  conf="${root}/etc/pacman.conf"
  mirror="${root}/etc/pacman.d/linuxmobile-mirrorlist"
  server='Server = https://github.com/linuxmobile/linuxmobile-PKGBUILD/releases/download/repo'

  _sysex_write_file "$mirror" 644 "$server"

  if [[ ! -f $conf ]]; then
    log_ok "[✓] ${conf} ausente; omitiendo sección [linuxmobile]."
    return 0
  fi
  if grep -Eq '^[[:space:]]*\[linuxmobile\][[:space:]]*$' "$conf"; then
    log_ok "[✓] [linuxmobile] ya está declarado en ${conf}."
    return 0
  fi

  log_change "[CAMBIO] Agregando [linuxmobile] en ${conf}..."
  CHANGES=$((CHANGES + 1))
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    return 0
  fi

  tmp="$(mktemp)"
  cat "$conf" > "$tmp"
  printf '\n[linuxmobile]\nSigLevel = Optional TrustAll\nInclude = /etc/pacman.d/linuxmobile-mirrorlist\n' >> "$tmp"
  _sysex_run_root install -Dm644 "$tmp" "$conf"
  rm -f "$tmp"
}

_sysex_environment_d() {
  local root=""
  root="$(_sysex_root)"

  _sysex_write_file "${root}/etc/environment.d/10-default-browser.conf" 644 \
    'BROWSER=google-chrome-stable'
  _sysex_write_file "${root}/etc/environment.d/90-kaku-board.conf" 644 \
    'OPENBOARD_STORE=/z/kaku-board/OpenBoard.sqlite'
  _sysex_write_file "${root}/etc/environment.d/99-t3code.conf" 644 \
    $'T3CODE_TELEMETRY_ENABLED=false\nT3CODE_OTEL_SDK_DISABLED=true'
}

_sysex_t3code_hosts() {
  local root="" hosts="" line="" tmp=""
  root="$(_sysex_root)"
  hosts="${root}/etc/hosts"
  line='0.0.0.0 ingest.t3.codes'

  if [[ -f $hosts ]] && grep -Fxq "$line" "$hosts"; then
    log_ok "[✓] ${hosts} ya bloquea ingest.t3.codes."
    return 0
  fi

  log_change "[CAMBIO] Bloqueando ingest.t3.codes en ${hosts}..."
  CHANGES=$((CHANGES + 1))
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    return 0
  fi

  tmp="$(mktemp)"
  if [[ -f $hosts ]]; then
    cat "$hosts" > "$tmp"
  fi
  printf '%s\n' "$line" >> "$tmp"
  _sysex_run_root install -Dm644 "$tmp" "$hosts"
  rm -f "$tmp"
}

_sysex_etc_gitconfig_safe_dirs() {
  local root="" cfg="" dir="" existing=""
  local -a needed=(
    "/z" "/z/*"
    "/zt" "/zt/*"
    "/z-drive" "/z-drive/*"
    "/z-home-repos" "/z-home-repos/*"
  )
  local -a missing=()

  root="$(_sysex_root)"
  cfg="${root}/etc/gitconfig"

  if ! command -v git > /dev/null 2>&1; then
    return 0
  fi

  existing="$(git config --file "$cfg" --get-all safe.directory 2> /dev/null || true)"
  for dir in "${needed[@]}"; do
    if ! grep -Fxq "$dir" <<< "$existing"; then
      missing+=("$dir")
    fi
  done

  if ((${#missing[@]} == 0)); then
    log_ok "[✓] ${cfg} ya declara safe.directory compartidos."
    return 0
  fi

  log_change "[CAMBIO] Agregando ${#missing[@]} safe.directory en ${cfg}..."
  CHANGES=$((CHANGES + ${#missing[@]}))
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    return 0
  fi

  _sysex_run_root install -d -m 755 "${cfg%/*}"
  for dir in "${missing[@]}"; do
    _sysex_run_root git config --file "$cfg" --add safe.directory "$dir"
  done
}

_sysex_systemctl() {
  if [[ -n ${SYSTEM_EXTRAS_SYSTEMCTL:-} ]]; then
    "$SYSTEM_EXTRAS_SYSTEMCTL" "$@"
  else
    _sysex_run_root systemctl "$@"
  fi
}

_sysex_install_tools_and_units() {
  local root="" assets_dir="" bin="" unit="" prev_changes=0
  local -a bins=(
    yt-audio yt-audio-playlist yt-video yt-video-playlist yt-x
    omarchy-personal-update rf-night-shutdown rf-gsr-block
  )
  local -a units=(
    omarchy-personal-update.service omarchy-personal-update.timer
    rf-gsr-block.service rf-gsr-block.timer
    rf-night-shutdown.service rf-night-shutdown.timer
    rf-night-guard.timer
    rf-night-warn15.service rf-night-warn15.timer
    rf-night-warn5.service rf-night-warn5.timer
  )
  local -a timers=(
    omarchy-personal-update.timer
    rf-gsr-block.timer
    rf-night-shutdown.timer
    rf-night-guard.timer
    rf-night-warn15.timer
    rf-night-warn5.timer
  )

  root="$(_sysex_root)"
  assets_dir="${HAKU_ROOT}/assets/system-extras"
  [[ -d $assets_dir ]] || return 0

  _sysex_install_file "${assets_dir}/yt-common.sh" "${root}/usr/local/lib/yt-tools/yt-common.sh" 644
  for bin in "${bins[@]}"; do
    _sysex_install_file "${assets_dir}/${bin}" "${root}/usr/local/bin/${bin}" 755
  done
  _sysex_install_file "${assets_dir}/spicetify-permissions.hook" \
    "${root}/etc/pacman.d/hooks/spicetify-permissions.hook" 644

  prev_changes=$CHANGES
  for unit in "${units[@]}"; do
    _sysex_install_file "${assets_dir}/systemd/${unit}" "${root}/etc/systemd/system/${unit}" 644
  done

  if [[ -z ${SYSTEM_EXTRAS_SYSTEMCTL:-} ]] && ! command -v systemctl > /dev/null 2>&1; then
    return 0
  fi

  if ((CHANGES > prev_changes)) && [[ ${DRY_RUN:-false} != "true" ]]; then
    _sysex_systemctl daemon-reload 2> /dev/null || true
  fi

  for unit in "${timers[@]}"; do
    if _sysex_systemctl is-enabled --quiet "$unit" 2> /dev/null; then
      continue
    fi
    log_change "[CAMBIO] Habilitando ${unit}..."
    CHANGES=$((CHANGES + 1))
    if [[ ${DRY_RUN:-false} != "true" ]]; then
      _sysex_systemctl enable --now "$unit" 2> /dev/null || true
    fi
  done
}

_sysex_services_and_groups() {
  local svc="" enabled="" active=""
  local -a services=(docker.service tailscaled.service)

  if [[ -n ${SYSTEM_EXTRAS_ROOT:-} && -z ${SYSTEM_EXTRAS_SYSTEMCTL:-} ]]; then
    return 0
  fi
  if [[ -z ${SYSTEM_EXTRAS_SYSTEMCTL:-} ]] && ! command -v systemctl > /dev/null 2>&1; then
    return 0
  fi

  for svc in "${services[@]}"; do
    local list_out=""
    list_out="$(_sysex_systemctl list-unit-files "$svc" --no-legend 2> /dev/null || true)"
    [[ $list_out == "${svc}"* ]] || continue
    enabled="$(_sysex_systemctl is-enabled "$svc" 2> /dev/null || true)"
    active="$(_sysex_systemctl is-active "$svc" 2> /dev/null || true)"
    if [[ $enabled == "enabled" && $active == "active" ]]; then
      log_ok "[✓] ${svc} ya está habilitado y activo."
      continue
    fi
    log_change "[CAMBIO] Habilitando e iniciando ${svc}..."
    CHANGES=$((CHANGES + 1))
    if [[ ${DRY_RUN:-false} != "true" ]]; then
      _sysex_systemctl enable --now "$svc"
    fi
  done
}

_sysex_xdg_trash() {
  local root="" user="" uid="" gid="" trash="" d="" ok=1
  local -a users=()
  root="$(_sysex_root)"

  if [[ -n ${SYSTEM_EXTRAS_TRASH_USERS:-} ]]; then
    read -r -a users <<< "$SYSTEM_EXTRAS_TRASH_USERS"
  elif command -v yq > /dev/null 2>&1 && [[ -f "${HAKU_ROOT}/dotfiles/.chezmoidata/profiles.yaml" ]]; then
    mapfile -t users < <(yq -r '.profiles.users | keys | .[]' "${HAKU_ROOT}/dotfiles/.chezmoidata/profiles.yaml")
  fi

  for user in "${users[@]}"; do
    [[ -n $user ]] || continue
    id -u "$user" > /dev/null 2>&1 || continue
    uid="$(id -u "$user")"
    gid="$(id -gn "$user")"
    trash="${root}/.Trash-${uid}"
    ok=1
    for d in "$trash" "$trash/files" "$trash/info"; do
      if [[ ! -d $d || $(stat -c %a "$d" 2> /dev/null || true) != "700" ]]; then
        ok=0
      fi
    done
    if ((ok == 1)) && [[ $(stat -c %u "$trash" 2> /dev/null || true) == "$uid" ]]; then
      continue
    fi
    log_change "[CAMBIO] Asegurando papelera XDG ${trash} para ${user}..."
    CHANGES=$((CHANGES + 1))
    if [[ ${DRY_RUN:-false} != "true" ]]; then
      _sysex_run_root install -d -m 700 -o "$uid" -g "$gid" "$trash" "$trash/files" "$trash/info"
    fi
  done
}

converge_system_extras() {
  _sysex_ipv4_prefer
  _sysex_linuxmobile_repo
  _sysex_environment_d
  _sysex_t3code_hosts
  _sysex_etc_gitconfig_safe_dirs
  _sysex_install_tools_and_units
  _sysex_services_and_groups
  _sysex_xdg_trash
}
