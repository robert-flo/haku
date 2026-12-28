# ═══════════════════════════════════════════════════════════════
# 🌐 WEBSITE — Wrappers delegating to website/Makefile
# ═══════════════════════════════════════════════════════════════
# 🎯 Purpose: Expose website workflows from the repository root without
#    colliding with root quality or bootstrap targets.
#
# 📎 Targets:
#    website            Show the website Makefile help catalog
#    website-<target>   Delegate to $(MAKE) -C website <target>

.PHONY: help-website website \
	website-doctor website-install website-og website-build \
	website-serve website-dev website-version website-clean \
	website-up website-test website-verify website-migrate website-deploy

# ═══════════════════════════════════════════════════════════════
# 🌐 HELP-WEBSITE - Show the root website wrapper catalog
# ═══════════════════════════════════════════════════════════════
# ──── Help: Summarizes website and website-<target> delegation targets. ────
help-website: ## Show website wrapper targets
	@printf "\n"
	@printf "$(CYAN)🌐 Website wrapper targets$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make website              Show the full website/Makefile help catalog\n"
	@printf "  make website-doctor       Audit the website development environment\n"
	@printf "  make website-install      Install npm dependencies and Daybook CLI\n"
	@printf "  make website-og           Install Playwright and Chromium (OG_FLAGS=...)\n"
	@printf "  make website-build        Build the vault into website/public/ (VERBOSE=1)\n"
	@printf "  make website-serve        Preview static site (ADDR=host:port)\n"
	@printf "  make website-dev          Start wrangler dev (DEV_PORT=...)\n"
	@printf "  make website-version      Print the Daybook CLI version\n"
	@printf "  make website-clean        Remove website/public/\n"
	@printf "  make website-up           Run doctor → install → og → build → dev\n"
	@printf "  make website-test         Run website test:worker and test:runtime\n"
	@printf "  make website-verify       Build the website and run website tests\n"
	@printf "  make website-migrate      Apply remote D1 migrations (requires CONFIRM=1)\n"
	@printf "  make website-deploy       Migrate remote D1 and deploy Worker (requires CONFIRM=1)\n"
	@printf "\n  $(DIM)Note: command-line overrides (CONFIRM=1, OG_FLAGS=..., VERBOSE=1, ADDR=..., DEV_PORT=...)$(NC)\n"
	@printf "  $(DIM)are forwarded automatically to website/Makefile.$(NC)\n"
	@printf "\n$(GREEN)  ✓ done$(NC)\n"
	@printf "\n$(YELLOW)📋 Quick Actions:$(NC)\n"
	@printf "$(DIM)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  • full website help: $(BLUE)make website$(NC)\n"
	@printf "  • check environment: $(BLUE)make website-doctor$(NC)\n"
	@printf "  • run website tests: $(BLUE)make website-test$(NC)\n\n"

# ═══════════════════════════════════════════════════════════════
# 🌐 WEBSITE - Show the website Makefile help catalog
# ═══════════════════════════════════════════════════════════════
website: ## Show the website/Makefile help catalog
	@$(MAKE) -C website help

# ═══════════════════════════════════════════════════════════════
# 🌐 WEBSITE-<TARGET> - Delegate to website/Makefile
# ═══════════════════════════════════════════════════════════════
website-doctor: ## Audit the website development environment
	@$(MAKE) -C website doctor

website-install: ## Install website npm dependencies and Daybook CLI
	@$(MAKE) -C website install

website-og: ## Install Playwright and Chromium in website/ (OG_FLAGS=...)
	@$(MAKE) -C website og

website-build: ## Build the vault into website/public/ (VERBOSE=1)
	@$(MAKE) -C website build

website-serve: ## Preview the static website (ADDR=host:port)
	@$(MAKE) -C website serve

website-dev: ## Start wrangler dev for website/ (DEV_PORT=...)
	@$(MAKE) -C website dev

website-version: ## Print the Daybook CLI version
	@$(MAKE) -C website version

website-clean: ## Remove website/public/
	@$(MAKE) -C website clean

website-up: ## Run website doctor → install → og → build → dev
	@$(MAKE) -C website up

website-test: ## Run website test:worker and test:runtime
	@$(MAKE) -C website test

website-verify: ## Build the website and run website tests
	@$(MAKE) -C website verify

website-migrate: ## Apply remote D1 migrations (requires CONFIRM=1)
	@$(MAKE) -C website migrate

website-deploy: ## Migrate remote D1 and deploy Worker (requires CONFIRM=1)
	@$(MAKE) -C website deploy
