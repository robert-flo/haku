#!/usr/bin/env bash
# Command module for stage 2 PADRE (b): drift-gated workspace permissions/ACLs
# and per-repo git config convergence. No-op for ROLE=hija.

set -Eeuo pipefail

workspace_perms_main() {
  case "$ROLE" in
    padre)
      ensure_workspace_permissions
      ensure_workspace_git_config
      ;;
    hija)
      log_ok "[✓] etapa de permisos y config git del workspace omitida (Modo HIJA)."
      ;;
    *)
      log_err "Rol inválido o vacío para permisos del workspace: '${ROLE}' (esperado: padre o hija)."
      exit 1
      ;;
  esac
}
