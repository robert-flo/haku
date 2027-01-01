#!/usr/bin/env bash
# Stage 2 HIJA of onboarding: Omarchy update (routed strictly through
# preflight_main as OMARCHY_PREFLIGHT_USER, never as niri), user provisioning,
# package reconciliation, and non-fatal Herdr refresh.
#
# External Omarchy commands expose no --check mode, so a stamp directory
# (OMARCHY_HIJA_STATE_DIR, defaulting under ~/.local/state/haku/omarchy-hija)
# ensures strict second-run idempotency (CHANGES=0, zero mutations).

set -Eeuo pipefail

# Returns the path to the stamp directory used for HIJA convergence markers.
omarchy_hija_state_dir() {
  printf '%s\n' "${OMARCHY_HIJA_STATE_DIR:-${USER_HOME}/.local/state/haku/omarchy-hija}"
}

hija_stamp_path() {
  printf '%s/%s\n' "$(omarchy_hija_state_dir)" "$1"
}

hija_mark_converged() {
  local stamp=""
  stamp="$(hija_stamp_path "$1")"
  mkdir -p -- "$(dirname "$stamp")"
  printf 'converged\n' > "$stamp"
}

# Stage 2.1 HIJA: updates Omarchy through preflight_main (as
# OMARCHY_PREFLIGHT_USER), or installs base packages (omarchy omarchy-settings)
# via pacman when omarchy is not yet present.
ensure_omarchy_hija_update() {
  local stamp=""
  stamp="$(hija_stamp_path "update")"

  if command -v omarchy > /dev/null 2>&1; then
    if [[ -f $stamp ]]; then
      log_ok "[✓] ya omarchy update fue ejecutado como ${OMARCHY_PREFLIGHT_USER}."
      return 0
    fi
    log_change "[CAMBIO] Ejecutando actualización de Omarchy como ${OMARCHY_PREFLIGHT_USER}..."
    CHANGES=$((CHANGES + 1))
    if [[ $DRY_RUN == "true" ]]; then
      PREFLIGHT_DRY_RUN=true preflight_main
      return 0
    fi
    preflight_main
    hija_mark_converged "update"
    return 0
  fi

  if pacman -Q omarchy omarchy-settings > /dev/null 2>&1; then
    log_ok "[✓] ya los paquetes base omarchy omarchy-settings están instalados."
    return 0
  fi

  log_change "[CAMBIO] Instalando paquetes sombreados base (omarchy omarchy-settings)..."
  CHANGES=$((CHANGES + 1))
  run pacman -S --needed --noconfirm omarchy omarchy-settings
}

# Stage 2.2 HIJA: provisions each user in UNIQUE_USERS (fatal if any fails).
provision_hija_users() {
  local target_u="" stamp="" current_user=""
  local -a elevation=(sudo)

  if ((${#UNIQUE_USERS[@]} == 0)); then
    log_ok "[✓] no hay usuarios pendientes de aprovisionamiento."
    return 0
  fi

  current_user="$(id -un)"
  if [[ ${HAKU_NON_INTERACTIVE:-0} == "1" ]]; then
    elevation+=(-n)
  fi
  for target_u in "${UNIQUE_USERS[@]}"; do
    stamp="$(hija_stamp_path "provision-${target_u}")"
    if [[ -f $stamp ]]; then
      log_ok "[✓] ya el entorno de ${target_u} ha sido materializado."
      continue
    fi
    log_change "[CAMBIO] Aprovisionando entorno para usuario '${target_u}' (omarchy provision user --force)..."
    CHANGES=$((CHANGES + 1))
    if [[ $DRY_RUN == "true" ]]; then
      if [[ $current_user == "$target_u" ]]; then
        printf '[DRY-RUN] omarchy provision user --force\n'
      else
        printf '[DRY-RUN] sudo -u %s omarchy provision user --force\n' "$target_u"
      fi
      continue
    fi
    if [[ $current_user == "$target_u" ]]; then
      omarchy provision user --force
    else
      "${elevation[@]}" -u "$target_u" omarchy provision user --force
    fi
    hija_mark_converged "provision-${target_u}"
    log_ok "[✓] ya el entorno de ${target_u} ha sido materializado."
  done
}

# Stage 2.3 HIJA: reconciles declared packages as OMARCHY_PREFLIGHT_USER (fatal).
reinstall_hija_packages() {
  local stamp=""
  stamp="$(hija_stamp_path "reinstall-pkgs")"

  if [[ -f $stamp ]]; then
    log_ok "[✓] ya los paquetes declarados de Omarchy fueron reconciliados."
    return 0
  fi

  log_change "[CAMBIO] Reconciliando paquetes declarados (omarchy reinstall pkgs)..."
  CHANGES=$((CHANGES + 1))
  if [[ $DRY_RUN == "true" ]]; then
    printf '[DRY-RUN] %s %s %s omarchy reinstall pkgs\n' \
      "$OMARCHY_PREFLIGHT_LOGIN_BIN" "${OMARCHY_PREFLIGHT_LOGIN_ARGS[*]}" "$OMARCHY_PREFLIGHT_USER"
    return 0
  fi

  require_preflight_user
  run_as_omarchy_user omarchy reinstall pkgs
  hija_mark_converged "reinstall-pkgs"
}

# Stage 2.4 HIJA: refreshes Herdr workspaces (non-fatal).
refresh_hija_herdr() {
  local herdr_rc=0

  log_info "Sincronizando espacios de Herdr (omarchy refresh herdr)..."
  if [[ $DRY_RUN == "true" ]]; then
    printf '[DRY-RUN] omarchy refresh herdr\n'
    return 0
  fi

  if ! command -v omarchy > /dev/null 2>&1; then
    log_warn "Comando 'omarchy' no disponible para refrescar Herdr; se continúa."
    return 0
  fi

  run_as_omarchy_user omarchy refresh herdr || herdr_rc=$?
  if ((herdr_rc == 0)); then
    log_ok "[✓] ya los espacios de Herdr fueron actualizados."
  else
    log_warn "omarchy refresh herdr falló (código ${herdr_rc}); se continúa porque es no fatal."
  fi
}
