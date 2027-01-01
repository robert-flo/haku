.DEFAULT_GOAL := help

RED := \033[0;31m
GREEN := \033[0;32m
YELLOW := \033[0;33m
BLUE := \033[0;34m
CYAN := \033[0;36m
DIM := \033[2m
NC := \033[0m

include make/docker.mk
include make/hooks.mk
include make/quality.mk
include make/website.mk
include make/install.mk
include make/doctor.mk
include make/forks.mk
include make/sync.mk
include make/sandbox.mk
include make/secrets.mk
include make/profiles.mk
include make/packages.mk
include make/daily.mk
include make/dotfiles.mk
include make/browser.mk
include make/git.mk

.PHONY: help repository-bootstrap
help: help-docker help-hooks help-quality help-website help-install help-doctor help-forks help-sync help-sandbox help-secrets help-profiles help-packages help-daily help-dotfiles help-browser help-git

# Same local step as Template: install the pre-commit Entrypoint.
# CONFIGURE_REMOTE is not wired here: haku does not ship the release-label
# or branch-protection targets from Template's make/git.mk.
repository-bootstrap: ## Install the local Quality Gate
	@printf "\n$(CYAN)repository-bootstrap · configuring this repository$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@$(MAKE) -s hooks-install
	@if [ "$(CONFIGURE_REMOTE)" = "1" ]; then \
		printf "  $(YELLOW)CONFIGURE_REMOTE=1 no está configurado en haku.$(NC)\n"; \
		printf "  Este repo no trae las etiquetas de release ni la protección de rama de Template.\n"; \
		exit 1; \
	else \
		printf "  $(DIM)remote repository setup skipped$(NC)\n"; \
	fi
