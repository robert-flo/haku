# ═══════════════════════════════════════════════════════════════════════════
# 🐙 FORKS — Flota de repositorios y upstreams (dúo forkhub)
# ═══════════════════════════════════════════════════════════════════════════

.PHONY: forks forks-audit forks-sync help-forks

help-forks: ## Show forkhub targets
	@printf "\n$(CYAN)🐙 Forkhub targets$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make forks                Estado de la flota de repositorios (forkhub status)\n"
	@printf "  make forks-audit          Auditoría de topología y divergencias (forkhub audit)\n"
	@printf "  make forks-sync           Sincroniza upstreams respetando ADR 0024 (forkhub sync-upstream)\n"

forks: ## [Forkhub] Estado de la flota de repositorios
ifeq ($(DRY_RUN),1)
	@echo "  ▶ [dry-run] forkhub status"
else
	@forkhub status
endif

forks-audit: ## [Forkhub] Audita topología y divergencias contra upstreams
ifeq ($(DRY_RUN),1)
	@echo "  ▶ [dry-run] forkhub audit"
else
	@forkhub audit
endif

forks-sync: ## [Forkhub] Sincroniza upstreams respetando directiva ADR 0024
ifeq ($(DRY_RUN),1)
	@echo "  ▶ [dry-run] forkhub sync-upstream --dry-run"
else
	@forkhub sync-upstream
endif
