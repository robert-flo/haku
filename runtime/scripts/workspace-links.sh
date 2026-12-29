#!/usr/bin/env bash
# Command module for stage 2 PADRE (c): system git safe.directory entries and
# declarative $ZROOT symlinks. No-op for ROLE=hija.

set -Eeuo pipefail

workspace_links_main() {
  case "$ROLE" in
    padre)
      ensure_git_safe_directories
      ensure_workspace_symlinks
      ;;
    hija)
      log_ok "[✓] etapa de safe.directory y symlinks omitida (Modo HIJA)."
      ;;
    *)
      log_err "Rol inválido o vacío para safe.directory y symlinks: '${ROLE}' (esperado: padre o hija)."
      exit 1
      ;;
  esac
}
