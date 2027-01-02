# ═══════════════════════════════════════════════════════════════════════════
# 🏠 DOTFILES — Multi-pack lifecycle (status, diff, apply, managed)
# ═══════════════════════════════════════════════════════════════════════════
# make apply = full sudo + --force por defecto (sistema + packs del usuario).
# Pasando PACK=<pack> aplica únicamente ese pack del usuario con --force.

PACK ?=
CHECK ?=

.PHONY: help-dotfiles status diff apply session-sync managed ignored

help-dotfiles: ## Show multi-pack dotfile lifecycle targets
	@printf "\n$(CYAN)🏠 Dotfiles (multi-pack)$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make status               Muestra drift por pack para el usuario actual (PACK=<p>)\n"
	@printf "  make diff                 Muestra diff completo por pack contra $$HOME (PACK=<p>)\n"
	@printf "  make apply                Apply completo (sudo una vez + --force: sistema + packs + session-sync; DRY_RUN=1)\n"
	@printf "  make session-sync         Sincroniza estado de sesión de usuario (PACK=<p>, CHECK=1, DRY_RUN=1)\n"
	@printf "  make managed              Lista archivos y symlinks gestionados por pack (PACK=<p>)\n"
	@printf "  make ignored              Lista rutas ignoradas por pack (PACK=<p>)\n"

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

apply: ## Full apply: sudo once + --force (network + duos + packages + system-extras + user packs; supports DRY_RUN=1, PACK=<p>)
	@printf "\n$(CYAN)⚡ apply · convergencia completa con --force ($(or $(USER),$(shell id -un)))$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@set -euo pipefail; \
	target_user="$(or $(USER),$(shell id -un))"; \
	ss_args=(--user "$$target_user"); \
	if [ -n "$(PACK)" ]; then ss_args+=(--only "$(PACK)"); fi; \
	if [ "$(DRY_RUN)" = "1" ] || [ "$(DRY_RUN)" = "true" ]; then ss_args+=(--dry-run); fi; \
	if [ -n "$(PACK)" ]; then \
		RF_APPLY_FULL=1 DRY_RUN="$(if $(filter 1 true,$(DRY_RUN)),true,false)" \
		"$(CURDIR)/runtime/scripts/packs.sh" reset-scripts "$$target_user" "$(PACK)"; \
		RF_APPLY_FULL=1 DRY_RUN="$(if $(filter 1 true,$(DRY_RUN)),true,false)" \
		"$(CURDIR)/runtime/scripts/packs.sh" apply "$$target_user" "$(PACK)"; \
		RF_APPLY_FULL=1 "$(CURDIR)/bin/haku" session-sync "$${ss_args[@]}"; \
	elif [ "$(DRY_RUN)" = "1" ]; then \
		RF_APPLY_FULL=1 DRY_RUN=true "$(CURDIR)/runtime/scripts/network-and-repos.sh"; \
		RF_APPLY_FULL=1 DRY_RUN=true "$(CURDIR)/runtime/scripts/duos.sh"; \
		RF_APPLY_FULL=1 DRY_RUN=true "$(CURDIR)/runtime/scripts/packages.sh"; \
		RF_APPLY_FULL=1 DRY_RUN=true "$(CURDIR)/runtime/scripts/system-extras.sh"; \
		RF_APPLY_FULL=1 DRY_RUN=true "$(CURDIR)/runtime/scripts/packs.sh" reset-scripts "$$target_user"; \
		RF_APPLY_FULL=1 DRY_RUN=true "$(CURDIR)/runtime/scripts/packs.sh" apply "$$target_user"; \
		RF_APPLY_FULL=1 "$(CURDIR)/bin/haku" session-sync "$${ss_args[@]}"; \
	else \
		sudo -v; \
		( while true; do sudo -n true; sleep 50; kill -0 "$$$$" 2>/dev/null || exit; done ) & \
		keepalive_pid=$$!; \
		trap 'kill "$$keepalive_pid" 2>/dev/null || true' EXIT; \
		RF_APPLY_FULL=1 DRY_RUN=false "$(CURDIR)/runtime/scripts/network-and-repos.sh"; \
		RF_APPLY_FULL=1 DRY_RUN=false "$(CURDIR)/runtime/scripts/duos.sh"; \
		RF_APPLY_FULL=1 DRY_RUN=false "$(CURDIR)/runtime/scripts/packages.sh"; \
		RF_APPLY_FULL=1 DRY_RUN=false "$(CURDIR)/runtime/scripts/system-extras.sh"; \
		RF_APPLY_FULL=1 DRY_RUN=false "$(CURDIR)/runtime/scripts/packs.sh" reset-scripts "$$target_user"; \
		RF_APPLY_FULL=1 DRY_RUN=false "$(CURDIR)/runtime/scripts/packs.sh" apply "$$target_user"; \
		RF_APPLY_FULL=1 "$(CURDIR)/bin/haku" session-sync "$${ss_args[@]}"; \
	fi

session-sync: ## Synchronize imperative user/graphical session state (PACK=<p>, CHECK=1, DRY_RUN=1)
	@set -euo pipefail; \
	target_user="$(or $(USER),$(shell id -un))"; \
	args=(--user "$$target_user"); \
	if [ -n "$(PACK)" ]; then args+=(--only "$(PACK)"); fi; \
	if [ "$(CHECK)" = "1" ] || [ "$(CHECK)" = "true" ]; then args+=(--check); fi; \
	if [ "$(DRY_RUN)" = "1" ] || [ "$(DRY_RUN)" = "true" ]; then args+=(--dry-run); fi; \
	"$(CURDIR)/bin/haku" session-sync "$${args[@]}"

managed: ## List managed files and symlinks across active packs
	@printf "\n$(CYAN)📋 managed · archivos gestionados por pack ($(or $(USER),$(shell id -un)))$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@"$(CURDIR)/runtime/scripts/packs.sh" managed "$(or $(USER),$(shell id -un))" "$(PACK)"

ignored: ## List ignored paths across active packs
	@printf "\n$(CYAN)📋 ignored · rutas ignoradas por pack ($(or $(USER),$(shell id -un)))$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@"$(CURDIR)/runtime/scripts/packs.sh" ignored "$(or $(USER),$(shell id -un))" "$(PACK)"
