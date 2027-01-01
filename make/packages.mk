# ═══════════════════════════════════════════════════════════════════════════
# 📦 PACKAGES — SSoT validation, summary, missing check & reconciliation
# ═══════════════════════════════════════════════════════════════════════════

JQ ?= jq
PACKAGES_FILE ?= $(CURDIR)/assets/packages.json
STACK_UPDATE_BIN ?= /usr/bin/rf-stack-update

.PHONY: help-packages packages-check packages-summary packages-missing packages-sync stack-update

help-packages: ## Show package manifest targets
	@printf "\n$(CYAN)📦 Package targets (assets/packages.json)$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make packages-check       Validate assets/packages.json (JSON, duplicates, no hypr*-git)\n"
	@printf "  make packages-summary     Show package counts by channel (official, personal, aur)\n"
	@printf "  make packages-missing     List declared packages not installed locally\n"
	@printf "  make packages-sync        Reconcile missing packages, Java 21 and wallpaper-collection\n"
	@printf "  make stack-update         Run packaged rf-stack-update (/usr/bin/rf-stack-update)\n"

packages-check: ## Validate assets/packages.json with jq and integrity checks
	@set -euo pipefail; \
	test -f "$(PACKAGES_FILE)" || { printf "$(RED)  ✗ missing $(PACKAGES_FILE)$(NC)\n" >&2; exit 1; }; \
	$(JQ) empty "$(PACKAGES_FILE)"; \
	dups="$$($(JQ) -r '.packages | to_entries[] | .value[]' "$(PACKAGES_FILE)" | sort | uniq -d)"; \
	if [ -n "$$dups" ]; then \
		printf "$(RED)  ✗ duplicate packages in $(PACKAGES_FILE):$(NC)\n%s\n" "$$dups" >&2; \
		exit 1; \
	fi; \
	bad="$$($(JQ) -r '.packages | to_entries[] | .value[]' "$(PACKAGES_FILE)" | grep -E '^(aquamarine-git|hypr.*-git)$$' || true)"; \
	if [ -n "$$bad" ]; then \
		printf "$(RED)  ✗ forbidden -git packages (break omarchy-splashd):$(NC)\n%s\n" "$$bad" >&2; \
		exit 1; \
	fi; \
	printf "$(GREEN)  ✓ $(PACKAGES_FILE) valid (0 duplicates, 0 forbidden -git)$(NC)\n"

packages-summary: ## Show package counts by channel
	@set -euo pipefail; \
	OFF="$$($(JQ) '.packages.official | length' "$(PACKAGES_FILE)")"; \
	PER="$$($(JQ) '.packages.personal | length' "$(PACKAGES_FILE)")"; \
	AUR="$$($(JQ) '.packages.aur | length' "$(PACKAGES_FILE)")"; \
	TOT="$$((OFF + PER + AUR))"; \
	printf "  $(DIM)official:$(NC)  %s\n" "$$OFF"; \
	printf "  $(DIM)personal:$(NC)  %s\n" "$$PER"; \
	printf "  $(DIM)aur:$(NC)       %s\n" "$$AUR"; \
	printf "  $(CYAN)total:$(NC)     %s\n" "$$TOT"

packages-missing: ## List declared packages not installed locally
	@set -euo pipefail; \
	if [ "$(DRY_RUN)" = "1" ]; then \
		printf "  ▶ [dry-run] compare $(PACKAGES_FILE) against pacman -Qq\n"; \
	elif ! command -v pacman > /dev/null 2>&1; then \
		printf "$(YELLOW)  ⚠ pacman not available on this host$(NC)\n"; \
	else \
		INSTALLED="$$(pacman -Qq | sort -u)"; \
		DECLARED="$$($(JQ) -r '.packages.official[], .packages.personal[], .packages.aur[]' "$(PACKAGES_FILE)" | sed 's|.*/||' | sort -u)"; \
		MISSING="$$(comm -23 <(printf '%s\n' "$$DECLARED") <(printf '%s\n' "$$INSTALLED"))"; \
		if [ -z "$$MISSING" ]; then \
			printf "$(GREEN)  ✓ all declared packages are installed$(NC)\n"; \
		else \
			COUNT="$$(printf '%s\n' "$$MISSING" | wc -l | tr -d ' ')"; \
			printf "$(YELLOW)  ⚠ %s declared package(s) not installed:$(NC)\n" "$$COUNT"; \
			printf '%s\n' "$$MISSING" | sed 's/^/    - /'; \
		fi; \
	fi

packages-sync: ## Reconcile missing packages from assets/packages.json
	@DRY_RUN="$(if $(filter 1 true,$(DRY_RUN)),true,false)" \
	PACKAGES_FILE="$(PACKAGES_FILE)" \
	"$(CURDIR)/runtime/scripts/packages.sh"

stack-update: ## Run packaged rf-stack-update (/usr/bin/rf-stack-update)
	@set -euo pipefail; \
	script="$(STACK_UPDATE_BIN)"; \
	if [ ! -x "$$script" ]; then \
		printf "$(RED)  ✗ %s not found or not executable$(NC)\n" "$$script" >&2; \
		exit 1; \
	fi; \
	if [ "$(DRY_RUN)" = "1" ]; then \
		printf '  ▶ [dry-run] %s\n' "$$script"; \
	else \
		"$$script"; \
	fi
