#!/usr/bin/env bash
# Stage 1.35: system-level convergence decoupled from rf-dotfiles (Bloque 1).
# Owns /etc/gai.conf (IPv4 preference), [linuxmobile] pacman repo,
# /etc/environment.d/{10-default-browser,99-t3code}.conf,
# /etc/hosts t3code block, /etc/gitconfig safe.directory, /usr/local/bin
# helpers (omarchy-personal-update, rf-gsr-block), pacman spicetify hook,
# systemd units/timers, SDDM/greetd policy, grok-cli purge, docker/tailscaled
# & docker/adbusers groups, and /.Trash-<uid>.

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

_sysex_pacman() {
  if [[ -n ${SYSTEM_EXTRAS_PACMAN_BIN:-} ]]; then
    "$SYSTEM_EXTRAS_PACMAN_BIN" "$@"
  else
    pacman "$@"
  fi
}

_sysex_pacman_root() {
  if [[ -n ${SYSTEM_EXTRAS_PACMAN_BIN:-} ]]; then
    "$SYSTEM_EXTRAS_PACMAN_BIN" "$@"
  else
    _sysex_run_root pacman "$@"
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
  printf '\n[linuxmobile]\nSigLevel = Optional DatabaseOptional\nInclude = /etc/pacman.d/linuxmobile-mirrorlist\n' >> "$tmp"
  _sysex_run_root install -Dm644 "$tmp" "$conf"
  rm -f "$tmp"

  if [[ -n ${SYSTEM_EXTRAS_PACMAN_BIN:-} ]] || [[ -z $root && $(command -v pacman 2> /dev/null || true) ]]; then
    _sysex_pacman_root -Sy --noconfirm
  fi
}

converge_network_and_repos() {
  _sysex_ipv4_prefer
  _sysex_linuxmobile_repo
}

_sysex_environment_d() {
  local root="" browser_bin="google-chrome-stable"
  root="$(_sysex_root)"

  _sysex_write_file "${root}/etc/environment.d/10-default-browser.conf" 644 \
    "BROWSER=${browser_bin}"
  _sysex_write_file "${root}/etc/environment.d/99-t3code.conf" 644 \
    $'T3CODE_TELEMETRY_ENABLED=false\nT3CODE_OTEL_SDK_DISABLED=true'

  # Propagación en caliente de BROWSER si hay sesión gráfica viva.
  if [[ -z $root && ${DRY_RUN:-false} != "true" ]]; then
    if command -v systemctl > /dev/null 2>&1 && systemctl --user show-environment > /dev/null 2>&1; then
      systemctl --user set-environment "BROWSER=${browser_bin}" 2> /dev/null || true
    fi
    if command -v dbus-update-activation-environment > /dev/null 2>&1 &&
      [[ -n ${DBUS_SESSION_BUS_ADDRESS:-} || -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/bus" ]]; then
      dbus-update-activation-environment --systemd "BROWSER=${browser_bin}" 2> /dev/null || true
    fi
  fi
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

_sysex_display_manager_sddm() {
  local greetd_state="" sddm_state="" dm="" state="" changed=0

  if [[ -n ${SYSTEM_EXTRAS_ROOT:-} && -z ${SYSTEM_EXTRAS_SYSTEMCTL:-} ]]; then
    return 0
  fi
  if [[ -z ${SYSTEM_EXTRAS_SYSTEMCTL:-} ]] && ! command -v systemctl > /dev/null 2>&1; then
    return 0
  fi
  if [[ -z ${SYSTEM_EXTRAS_PACMAN_BIN:-} ]] && ! command -v pacman > /dev/null 2>&1; then
    return 0
  fi
  if ! _sysex_pacman -Qq sddm > /dev/null 2>&1; then
    return 0
  fi

  greetd_state="$(_sysex_systemctl is-enabled greetd 2> /dev/null || true)"
  sddm_state="$(_sysex_systemctl is-enabled sddm 2> /dev/null || true)"

  if [[ $greetd_state != "masked" ]]; then
    log_change "[CAMBIO] Enmascarando greetd (${greetd_state:-unmasked} → masked)..."
    CHANGES=$((CHANGES + 1))
    changed=1
    if [[ ${DRY_RUN:-false} != "true" ]]; then
      _sysex_systemctl mask greetd
    fi
  fi

  for dm in gdm lightdm ly greetd; do
    state="$(_sysex_systemctl is-enabled "$dm" 2> /dev/null || true)"
    if [[ $state == "enabled" || $state == "enabled-runtime" ]]; then
      log_change "[CAMBIO] Deshabilitando display manager competidor ${dm}..."
      CHANGES=$((CHANGES + 1))
      changed=1
      if [[ ${DRY_RUN:-false} != "true" ]]; then
        _sysex_systemctl disable "$dm" || true
      fi
    fi
  done

  if [[ $sddm_state != "enabled" ]]; then
    log_change "[CAMBIO] Habilitando SDDM como display manager..."
    CHANGES=$((CHANGES + 1))
    changed=1
    if [[ ${DRY_RUN:-false} != "true" ]]; then
      _sysex_systemctl enable --force sddm
    fi
  fi

  if [[ ${DRY_RUN:-false} == "true" ]]; then
    return 0
  fi

  if ((changed == 1)); then
    _sysex_systemctl daemon-reload 2> /dev/null || true
  fi

  greetd_state="$(_sysex_systemctl is-enabled greetd 2> /dev/null || true)"
  sddm_state="$(_sysex_systemctl is-enabled sddm 2> /dev/null || true)"
  if [[ $greetd_state != "masked" || $sddm_state != "enabled" ]]; then
    log_err "system-extras: política SDDM/greetd no convergió (sddm=${sddm_state} greetd=${greetd_state})."
    return 1
  fi
  log_ok "[✓] Display manager: sddm habilitado, greetd enmascarado."
}

_sysex_purge_grok_cli() {
  if [[ -z ${SYSTEM_EXTRAS_PACMAN_BIN:-} ]] && ! command -v pacman > /dev/null 2>&1; then
    return 0
  fi
  if ! _sysex_pacman -Qi grok-cli > /dev/null 2>&1; then
    log_ok "[✓] grok-cli de omarchy no está instalado."
    return 0
  fi
  log_change "[CAMBIO] Desinstalando grok-cli de omarchy..."
  CHANGES=$((CHANGES + 1))
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    return 0
  fi
  _sysex_pacman_root -Rns --noconfirm grok-cli
}

_sysex_install_tools_and_units() {
  local root="" unit="" list_out=""
  local -a timers=(
    omarchy-personal-update.timer
    rf-gsr-block.timer
    rf-night-shutdown.timer
    rf-night-guard.timer
    rf-night-warn15.timer
    rf-night-warn5.timer
  )

  root="$(_sysex_root)"

  if [[ -z ${SYSTEM_EXTRAS_SYSTEMCTL:-} ]] && ! command -v systemctl > /dev/null 2>&1; then
    return 0
  fi

  # Asegurar rf-night-shutdown.service en boot si está instalado (dúo rf-night-shutdown).
  list_out="$(_sysex_systemctl list-unit-files rf-night-shutdown.service --no-legend 2> /dev/null || true)"
  if [[ $list_out == rf-night-shutdown.service* ]]; then
    if ! _sysex_systemctl is-enabled --quiet rf-night-shutdown.service 2> /dev/null; then
      log_change "[CAMBIO] Habilitando rf-night-shutdown.service (boot)..."
      CHANGES=$((CHANGES + 1))
      if [[ ${DRY_RUN:-false} != "true" ]]; then
        _sysex_systemctl enable rf-night-shutdown.service
      fi
    fi
  fi

  for unit in "${timers[@]}"; do
    list_out="$(_sysex_systemctl list-unit-files "$unit" --no-legend 2> /dev/null || true)"
    if [[ $list_out != "${unit}"* ]]; then
      continue
    fi
    if _sysex_systemctl is-enabled --quiet "$unit" 2> /dev/null &&
      _sysex_systemctl is-active --quiet "$unit" 2> /dev/null; then
      continue
    fi
    log_change "[CAMBIO] Habilitando e iniciando ${unit}..."
    CHANGES=$((CHANGES + 1))
    if [[ ${DRY_RUN:-false} != "true" ]]; then
      _sysex_systemctl enable --now "$unit"
    fi
  done

  # Arranque inmediato de rf-gsr-block y verificación en caliente de ventana nocturna.
  if [[ ${DRY_RUN:-false} != "true" ]]; then
    list_out="$(_sysex_systemctl list-unit-files rf-gsr-block.service --no-legend 2> /dev/null || true)"
    if [[ $list_out == rf-gsr-block.service* ]] && [[ -n ${SYSTEM_EXTRAS_SYSTEMCTL:-} || -x "${root}/usr/bin/rf-gsr-block" ]]; then
      _sysex_systemctl start rf-gsr-block.service
    fi
    list_out="$(_sysex_systemctl list-unit-files rf-night-shutdown.service --no-legend 2> /dev/null || true)"
    if [[ $list_out == rf-night-shutdown.service* ]] && [[ -n ${SYSTEM_EXTRAS_SYSTEMCTL:-} || -x "${root}/usr/bin/rf-night-shutdown" ]]; then
      _sysex_systemctl start rf-night-shutdown.service
    fi
  fi
}

_sysex_ensure_user_groups() {
  local user="" grp=""
  local -a users=()
  local -a groups=(docker adbusers)

  if [[ -n ${SYSTEM_EXTRAS_ROOT:-} && -z ${SYSTEM_EXTRAS_USERMOD_BIN:-} ]]; then
    return 0
  fi

  if [[ -n ${SYSTEM_EXTRAS_GROUP_USERS:-} ]]; then
    read -r -a users <<< "$SYSTEM_EXTRAS_GROUP_USERS"
  elif [[ -n ${HAKU_CONFIG:-} ]]; then
    mapfile -t users < <(
      jq -r '.profiles.users | to_entries[] | select((.value.disposable // false) == false) | .key' <<< "$HAKU_CONFIG"
    )
  fi

  for grp in "${groups[@]}"; do
    if [[ -z ${SYSTEM_EXTRAS_USERMOD_BIN:-} ]] && ! getent group "$grp" > /dev/null 2>&1; then
      continue
    fi
    for user in "${users[@]}"; do
      [[ -n $user ]] || continue
      if [[ -z ${SYSTEM_EXTRAS_USERMOD_BIN:-} ]]; then
        id "$user" > /dev/null 2>&1 || continue
        if [[ " $(id -nG "$user") " == *" ${grp} "* ]]; then
          continue
        fi
      fi
      log_change "[CAMBIO] Agregando ${user} al grupo ${grp}..."
      CHANGES=$((CHANGES + 1))
      if [[ ${DRY_RUN:-false} != "true" ]]; then
        if [[ -n ${SYSTEM_EXTRAS_USERMOD_BIN:-} ]]; then
          "$SYSTEM_EXTRAS_USERMOD_BIN" -aG "$grp" "$user"
        else
          _sysex_run_root usermod -aG "$grp" "$user"
        fi
      fi
    done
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

  _sysex_ensure_user_groups
}

_sysex_xdg_trash() {
  local root="" user="" uid="" gid="" trash="" d="" ok=1
  local -a users=()
  root="$(_sysex_root)"

  if [[ -n ${SYSTEM_EXTRAS_TRASH_USERS:-} ]]; then
    read -r -a users <<< "$SYSTEM_EXTRAS_TRASH_USERS"
  elif [[ -n ${HAKU_CONFIG:-} ]]; then
    mapfile -t users < <(jq -r '.profiles.users | keys_unsorted[]' <<< "$HAKU_CONFIG")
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
    if ((ok == 1)); then
      if [[ -n $root && $EUID -ne 0 ]] || [[ $(stat -c %u "$trash" 2> /dev/null || true) == "$uid" ]]; then
        continue
      fi
    fi
    log_change "[CAMBIO] Asegurando papelera XDG ${trash} para ${user}..."
    CHANGES=$((CHANGES + 1))
    if [[ ${DRY_RUN:-false} != "true" ]]; then
      if [[ -n $root && $EUID -ne 0 ]]; then
        install -d -m 700 "$trash" "$trash/files" "$trash/info"
      else
        _sysex_run_root install -d -m 700 -o "$uid" -g "$gid" "$trash" "$trash/files" "$trash/info"
      fi
    fi
  done
}

_sysex_cleanup_legacy_hooks() {
  local root="" hook=""
  root="$(_sysex_root)"
  hook="${root}/etc/pacman.d/hooks/spicetify-permissions.hook"

  [[ -e $hook ]] || return 0
  if [[ -n ${SYSTEM_EXTRAS_PACMAN_BIN:-} ]] || command -v pacman > /dev/null 2>&1; then
    if _sysex_pacman -Qo "$hook" > /dev/null 2>&1; then
      return 0
    fi
  fi

  log_change "[CAMBIO] Eliminando hook huérfano ${hook}..."
  CHANGES=$((CHANGES + 1))
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    return 0
  fi
  _sysex_run_root rm -f "$hook"
}

converge_system_extras() {
  converge_network_and_repos
  _sysex_environment_d
  _sysex_t3code_hosts
  _sysex_etc_gitconfig_safe_dirs
  _sysex_display_manager_sddm
  _sysex_purge_grok_cli
  _sysex_cleanup_legacy_hooks
  _sysex_install_tools_and_units
  _sysex_services_and_groups
  _sysex_xdg_trash
}
