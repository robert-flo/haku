#!/usr/bin/env bash
# Command module for stage 2 PADRE (d): Live Mode via `omarchy dev link`
# executed as OMARCHY_PREFLIGHT_USER. No-op for ROLE=hija.

set -Eeuo pipefail

omarchy_dev_link_main() {
  case "$ROLE" in
    padre)
      ensure_omarchy_dev_link
      ;;
    hija)
      log_ok "[✓] etapa de Modo Live omitida (Modo HIJA)."
      ;;
    *)
      log_err "Rol inválido o vacío para Modo Live: '${ROLE}' (esperado: padre o hija)."
      exit 1
      ;;
  esac
}
