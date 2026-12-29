#!/usr/bin/env bash
# Stage 3 of onboarding: read-only final verification of Omarchy packages,
# pacman repository availability, and `omarchy dev status` (for PADRE),
# followed by the summary and optional --full delegation.

set -Eeuo pipefail

# Verifies required Omarchy packages according to ROLE.
verify_omarchy_packages() {
  case "$ROLE" in
    padre)
      if ! pacman -Q omarchy omarchy-settings > /dev/null 2>&1 &&
        ! pacman -Q omarchy-dev omarchy-settings-dev > /dev/null 2>&1; then
        log_err "Fallo de verificación: en modo PADRE debe estar instalado 'omarchy omarchy-settings' o 'omarchy-dev omarchy-settings-dev'."
        exit 1
      fi
      ;;
    hija)
      if ! pacman -Q omarchy omarchy-settings > /dev/null 2>&1; then
        log_err "Fallo de verificación: en modo HIJA debe estar instalado 'omarchy omarchy-settings'."
        exit 1
      fi
      ;;
    *)
      log_err "Rol inválido o vacío para verificación final: '${ROLE}' (esperado: padre o hija)."
      exit 1
      ;;
  esac
  log_ok "[✓] ya los paquetes omarchy requeridos están verificados."
}

# Verifies that the configured pacman repository is visible to pacman.
verify_pacman_personal_repo() {
  if ! pacman -Sl "$PACMAN_REPO_NAME" > /dev/null 2>&1; then
    log_err "Fallo de verificación: el repositorio [${PACMAN_REPO_NAME}] no está disponible en pacman."
    exit 1
  fi
  log_ok "[✓] ya el repositorio [${PACMAN_REPO_NAME}] está verificado."
}

# Verifies `omarchy dev status` as OMARCHY_PREFLIGHT_USER when in PADRE mode.
verify_omarchy_dev_status() {
  if [[ $ROLE != "padre" ]] || ! command -v omarchy > /dev/null 2>&1; then
    return 0
  fi

  if ! run_as_omarchy_user omarchy dev status > /dev/null 2>&1; then
    log_err "Fallo de verificación: 'omarchy dev status' falló para el usuario ${OMARCHY_PREFLIGHT_USER}."
    exit 1
  fi
  log_ok "[✓] ya 'omarchy dev status' verificó el enlace de desarrollo."
}

# Prints the final summary of planned/applied changes.
print_onboarding_summary() {
  printf '\n==========================================================================\n'
  if [[ $DRY_RUN == "true" ]]; then
    printf 'Cambios previstos: %d\n' "$CHANGES"
  else
    printf 'Cambios aplicados: %d\n' "$CHANGES"
  fi
  log_ok "Onboarding completado exitosamente en Modo: ${ROLE^^}."
  printf '==========================================================================\n'
}

# Optionally delegates to the configured converge binary/script when --full
# is enabled.
run_full_convergence() {
  local converge_bin="${WORKSTATION_CONVERGE_BIN:-}"
  local -a conv_args=()

  if [[ $FULL_CONVERGENCE != "true" || -z $converge_bin || ! -x $converge_bin ]]; then
    return 0
  fi

  if [[ -n $ONLY_USER ]]; then
    log_info "=== Ejecutando Convergencia Integral (--full --only-user ${ONLY_USER}) ==="
    conv_args+=(--only-user "$ONLY_USER")
  else
    log_info "=== Ejecutando Convergencia Integral (--full) ==="
  fi
  if [[ $DRY_RUN == "true" ]]; then
    conv_args+=(--dry-run)
  fi
  "$converge_bin" "${conv_args[@]}"
}
