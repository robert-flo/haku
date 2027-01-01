# ═══════════════════════════════════════════════════════════════════════════
# 🧩 PROFILES — Introspección y aplicación de packs modulares (profiles.yaml)
# ═══════════════════════════════════════════════════════════════════════════

.PHONY: profile-show help-profiles

help-profiles: ## Show modular profile and pack targets
	@printf "\n$(CYAN)🧩 Profiles & Packs targets$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make profile-show         Muestra la matriz de usuarios, shells y packs (USER=<u>|all)\n"

profile-show: ## [Perfiles] Muestra perfil, shell, sesión SDDM y packs activos (USER=<u>|all)
	@bash "$(CURDIR)/runtime/scripts/packs.sh" show "$(if $(filter command line,$(origin USER)),$(USER),all)"
