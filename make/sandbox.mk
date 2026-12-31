# ═══════════════════════════════════════════════════════════════════════════
# 🏝️ SANDBOX — Entorno desechable sobre Btrfs
# ═══════════════════════════════════════════════════════════════════════════

.PHONY: sandbox-status sandbox-reset help-sandbox

help-sandbox: ## Show sandbox Btrfs targets
	@printf "\n$(CYAN)🏝️ Sandbox targets$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make sandbox-status       Estado del subvolumen y snapshots del sandbox\n"
	@printf "  make sandbox-reset        Rollback instantáneo de fábrica para sandbox\n"

sandbox-status: ## [Sandbox] Consulta estado del subvolumen y snapshots del sandbox
ifeq ($(DRY_RUN),1)
	@echo "  ▶ [dry-run] sudo sandbox-btrfs-manager.sh status"
else
	@sudo sandbox-btrfs-manager.sh status
endif

sandbox-reset: ## [Sandbox] Rollback instantáneo de fábrica para el usuario sandbox
ifeq ($(DRY_RUN),1)
	@echo "  ▶ [dry-run] sudo sandbox-btrfs-manager.sh reset"
else
	@sudo sandbox-btrfs-manager.sh reset
endif
