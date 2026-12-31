# ═══════════════════════════════════════════════════════════════════════════
# 🔄 SYNC — Almacenamiento y sincronización (/z-drive y nube vía synchub)
# ═══════════════════════════════════════════════════════════════════════════

SYNCHUB_RCLONE_CONFIG ?= /etc/rclone/rclone.conf

.PHONY: sync sync-status help-sync

help-sync: ## Show synchub targets
	@printf "\n$(CYAN)🔄 Synchub targets$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make sync                 Sincroniza todos los targets activos (synchub sync --all)\n"
	@printf "  make sync-status          Estado de sincronizaciones /z-drive y nube (synchub status)\n"

sync: ## [Almacenamiento] Sincronización integral de targets activos (synchub)
ifeq ($(DRY_RUN),1)
	@echo "  ▶ [dry-run] sudo env RCLONE_CONFIG=$(SYNCHUB_RCLONE_CONFIG) synchub sync --all --dry-run"
else
	@sudo env RCLONE_CONFIG=$(SYNCHUB_RCLONE_CONFIG) synchub sync --all
endif

sync-status: ## [Diagnóstico] Estado en tiempo real de sincronizaciones (synchub)
ifeq ($(DRY_RUN),1)
	@echo "  ▶ [dry-run] sudo env RCLONE_CONFIG=$(SYNCHUB_RCLONE_CONFIG) synchub status"
else
	@sudo env RCLONE_CONFIG=$(SYNCHUB_RCLONE_CONFIG) synchub status
endif
