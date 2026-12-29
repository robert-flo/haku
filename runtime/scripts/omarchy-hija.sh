#!/usr/bin/env bash
# Command module for stage 2 HIJA: Omarchy update (via preflight_main as
# OMARCHY_PREFLIGHT_USER), user provisioning, package reconciliation, and
# non-fatal Herdr refresh. No-op for ROLE=padre.

set -Eeuo pipefail

omarchy_hija_main() {
  case "$ROLE" in
    hija)
      ensure_omarchy_hija_update
      provision_hija_users
      reinstall_hija_packages
      refresh_hija_herdr
      ;;
    padre)
      log_ok "[✓] etapa HIJA omitida (Modo PADRE)."
      ;;
    *)
      log_err "Rol inválido o vacío para etapa HIJA: '${ROLE}' (esperado: padre o hija)."
      exit 1
      ;;
  esac
}
