# ═══════════════════════════════════════════════════════════════════════════
# ☀️ DAILY — Tablero diario, pérdida local, pull, safe y root
# ═══════════════════════════════════════════════════════════════════════════

HAKU_CANONICAL_DIR ?= $(if $(wildcard /z/haku/.git),/z/haku,$(CURDIR))
GIT ?= git
GIT_REMOTE ?= origin
BASE_BRANCH ?= main
PACK ?=

.PHONY: help-daily morning lose pull safe root

help-daily: ## Show daily workstation targets
	@printf "\n$(CYAN)☀️  Día a día (haku multi-pack)$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make morning              Tablero de solo lectura (commit, packs, sudo, lose, scripts)\n"
	@printf "  make lose                 Archivos del home que un apply pisaría (soporta PACK=<pack>)\n"
	@printf "  make pull                 Actualiza $(HAKU_CANONICAL_DIR) y el clon actual (--ff-only)\n"
	@printf "  make safe                 Aplica packs del usuario solo si lose está vacío\n"
	@printf "  make root                 Solo sistema (packages.json + system-extras); no toca el home\n"

morning: ## Read-only board (commit, profile, packs, sudo, lose, scripts)
	@printf "\n$(CYAN)☀️  morning · estado de haku y packs$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@DRY_RUN="$(if $(filter 1 true,$(DRY_RUN)),true,false)" \
	GIT_REMOTE="$(GIT_REMOTE)" \
	BASE_BRANCH="$(BASE_BRANCH)" \
	"$(CURDIR)/runtime/scripts/packs.sh" morning "$(or $(USER),$(shell id -un))" "$(HAKU_CANONICAL_DIR)"

lose: ## List home files an apply would overwrite or delete
	@printf "\n$(CYAN)⚠️  lose · archivos locales que un apply pisaría$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@set -euo pipefail; \
	if "$(CURDIR)/runtime/scripts/packs.sh" lose "$(or $(USER),$(shell id -un))" "$(PACK)"; then \
		printf "$(GREEN)  ✓ nada que perder — seguro correr 'make safe'$(NC)\n"; \
	else \
		printf "$(YELLOW)  ⚠ hay archivos locales con cambios; revisá con 'make diff'$(NC)\n"; \
		exit 1; \
	fi

pull: ## Pull origin/main into canonical /z/haku and invoking clone
	@printf "\n$(CYAN)⬇️  pull · actualizando haku ($(GIT_REMOTE)/$(BASE_BRANCH))$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@set -euo pipefail; \
	for repo in "$(HAKU_CANONICAL_DIR)" "$(CURDIR)"; do \
		[ -d "$$repo/.git" ] || [ -f "$$repo/.git" ] || continue; \
		if [ "$(DRY_RUN)" = "1" ]; then \
			printf "  ▶ [dry-run] $(GIT) -C %s pull --ff-only $(GIT_REMOTE) $(BASE_BRANCH)\n" "$$repo"; \
		elif [ -n "$$($(GIT) -C "$$repo" status --porcelain)" ]; then \
			printf "$(YELLOW)  ⚠ %s tiene cambios sin commit; omitido$(NC)\n" "$$repo"; \
		else \
			printf "  ▶ %s\n" "$$repo"; \
			$(GIT) -C "$$repo" pull --ff-only "$(GIT_REMOTE)" "$(BASE_BRANCH)"; \
		fi; \
	done

safe: ## Apply user packs only when lose is empty (never overwrites local edits)
	@printf "\n$(CYAN)🛡️  safe · apply seguro de packs (solo si lose está vacío)$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@DRY_RUN="$(if $(filter 1 true,$(DRY_RUN)),true,false)" \
	"$(CURDIR)/runtime/scripts/packs.sh" safe "$(or $(USER),$(shell id -un))" "$(PACK)"

root: ## Run system stages only (packages.json + system-extras); does not touch $HOME
	@printf "\n$(CYAN)🔐 root · paquetes SSoT y extras de sistema$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@set -euo pipefail; \
	if [ "$(DRY_RUN)" = "1" ]; then \
		DRY_RUN=true "$(CURDIR)/runtime/scripts/packages.sh"; \
		DRY_RUN=true "$(CURDIR)/runtime/scripts/system-extras.sh"; \
	else \
		sudo -v; \
		DRY_RUN=false "$(CURDIR)/runtime/scripts/packages.sh"; \
		DRY_RUN=false "$(CURDIR)/runtime/scripts/system-extras.sh"; \
	fi
