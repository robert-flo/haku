#!/usr/bin/env bash
# Command module for stage 2 PADRE (a): meta-workspace deployment, child repo
# alignment, and non-fatal .code-workspace verification. No-op for ROLE=hija.

set -Eeuo pipefail

workspace_main() {
  case "$ROLE" in
    padre)
      log_info "PADRE no corre 'omarchy update': el par -dev viene de ${DEV_DIR} vía 'omarchy dev link'."
      ensure_meta_workspace
      ensure_workspace_child_repos
      check_workspace_code_file
      ;;
    hija)
      log_ok "[✓] etapa de meta-workspace omitida (Modo HIJA)."
      ;;
    *)
      log_err "Rol inválido o vacío para el meta-workspace: '${ROLE}' (esperado: padre o hija)."
      exit 1
      ;;
  esac
}
