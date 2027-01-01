# ═══════════════════════════════════════════════════════════════════════════
# 🏠 DOTFILES — Multi-pack lifecycle (status, diff, apply, managed)
# ═══════════════════════════════════════════════════════════════════════════
# make apply = full sudo + --force por defecto (sistema + packs del usuario).
# Pasando PACK=<pack> aplica únicamente ese pack del usuario con --force.

PACK ?=

.PHONY: help-dotfiles status diff apply managed

help-dotfiles: ## Show multi-pack dotfile lifecycle targets
	@printf "\n$(CYAN)🏠 Dotfiles (multi-pack)$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make status               Muestra drift por pack para el usuario actual (PACK=<p>)\n"
	@printf "  make diff                 Muestra diff completo por pack contra $$HOME (PACK=<p>)\n"
	@printf "  make apply                Apply completo (sudo una vez + --force: sistema + packs; DRY_RUN=1)\n"
	@printf "  make managed              Lista archivos y symlinks gestionados por pack (PACK=<p>)\n"

status: ## Show pending changes across active packs for current user
	@printf "\n$(CYAN)📊 status · drift por pack ($(or $(USER),$(shell id -un)))$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@out="$$("$(CURDIR)/runtime/scripts/packs.sh" status "$(or $(USER),$(shell id -un))" "$(PACK)")"; \
	if [ -z "$$out" ]; then \
		printf "$(GREEN)  ✓ sin drift en ningún pack activo$(NC)\n"; \
	else \
		printf '%s\n' "$$out"; \
	fi

diff: ## Show full diff across active packs against $HOME
	@printf "\n$(CYAN)🔍 diff · diferencias contra $$HOME ($(or $(USER),$(shell id -un)))$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@"$(CURDIR)/runtime/scripts/packs.sh" diff "$(or $(USER),$(shell id -un))" "$(PACK)"

apply: ## Full apply: sudo once + --force (packages + system-extras + user packs; supports DRY_RUN=1, PACK=<p>)
	@printf "\n$(CYAN)⚡ apply · convergencia completa con --force ($(or $(USER),$(shell id -un)))$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@set -euo pipefail; \
	target_user="$(or $(USER),$(shell id -un))"; \
	if [ -n "$(PACK)" ]; then \
		DRY_RUN="$(if $(filter 1 true,$(DRY_RUN)),true,false)" \
		"$(CURDIR)/runtime/scripts/packs.sh" apply "$$target_user" "$(PACK)"; \
	elif [ "$(DRY_RUN)" = "1" ]; then \
		DRY_RUN=true "$(CURDIR)/runtime/scripts/packages.sh"; \
		DRY_RUN=true "$(CURDIR)/runtime/scripts/system-extras.sh"; \
		DRY_RUN=true "$(CURDIR)/runtime/scripts/packs.sh" apply "$$target_user"; \
	else \
		sudo -v; \
		( while true; do sudo -n true; sleep 50; kill -0 "$$$$" 2>/dev/null || exit; done ) & \
		keepalive_pid=$$!; \
		trap 'kill "$$keepalive_pid" 2>/dev/null || true' EXIT; \
		DRY_RUN=false "$(CURDIR)/runtime/scripts/packages.sh"; \
		DRY_RUN=false "$(CURDIR)/runtime/scripts/system-extras.sh"; \
		DRY_RUN=false "$(CURDIR)/runtime/scripts/packs.sh" apply "$$target_user"; \
	fi

managed: ## List managed files and symlinks across active packs
	@printf "\n$(CYAN)📋 managed · archivos gestionados por pack ($(or $(USER),$(shell id -un)))$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@"$(CURDIR)/runtime/scripts/packs.sh" managed "$(or $(USER),$(shell id -un))" "$(PACK)"
