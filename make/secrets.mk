# ═══════════════════════════════════════════════════════════════════════════
# 🔐 SECRETS — Gestión y verificación de secretos cifrados (dúo aur-secrets)
# ═══════════════════════════════════════════════════════════════════════════

.PHONY: secrets lock-secrets test-secrets help-secrets

help-secrets: ## Show aur-secrets targets
	@printf "\n$(CYAN)🔐 Secrets targets$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make secrets              Desbloquea y aprovisiona secretos (aur-secrets unlock)\n"
	@printf "  make lock-secrets         Empaqueta y recifra el bundle (aur-secrets lock)\n"
	@printf "  make test-secrets         Verifica que el bundle descifra (aur-secrets test)\n"

secrets: ## [Secretos] Desbloquea y aprovisiona secretos en todos los usuarios
ifeq ($(DRY_RUN),1)
	@echo "  ▶ [dry-run] aur-secrets unlock"
else
	@aur-secrets unlock
endif

lock-secrets: ## [Secretos] Empaqueta y recifra el bundle de secretos (age)
ifeq ($(DRY_RUN),1)
	@echo "  ▶ [dry-run] aur-secrets lock"
else
	@aur-secrets lock
endif

test-secrets: ## [Secretos] Verifica que el bundle de secretos pueda descifrarse
ifeq ($(DRY_RUN),1)
	@echo "  ▶ [dry-run] aur-secrets test"
else
	@aur-secrets test
endif
