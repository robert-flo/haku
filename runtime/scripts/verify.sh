#!/usr/bin/env bash
# Command module for stage 3: read-only final system verification, summary,
# and optional --full convergence delegation. The runtime must already be
# loaded and ROLE set.

set -Eeuo pipefail

verify_main() {
  log_info "=== [Etapa 3/4] Verificación del Estado del Sistema ==="
  if [[ $DRY_RUN == "true" ]]; then
    log_info "[DRY-RUN] En ejecución real se auditarán: paquetes omarchy, disponibilidad del repositorio [${PACMAN_REPO_NAME}] y omarchy dev status."
  else
    verify_omarchy_packages
    verify_pacman_personal_repo
    verify_omarchy_dev_status
    log_ok "[✓] ya todas las comprobaciones del sistema pasaron exitosamente."
  fi

  print_onboarding_summary
  run_full_convergence
}
