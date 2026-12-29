# ═══════════════════════════════════════════════════════════════
# 📦 INSTALL — Apply haku chezmoi, then rf-dotfiles
# ═══════════════════════════════════════════════════════════════
# 🎯 Purpose: Orchestrate both chezmoi sources from haku.
#    haku is applied first, with its own config and state.
#    rf-dotfiles is applied afterwards with its full daily apply.
#    If both sources own the same destination file or symlink,
#    install stops before either apply.
#
#   make install            Apply haku, then rf-dotfiles
#   make install DRY_RUN=1  Preview without modifying the home

CHEZMOI_BIN ?= chezmoi
HAKU_SOURCE_DIR ?= $(CURDIR)
RF_DOTFILES_DIR ?= $(shell HAKU_ROOT="$(CURDIR)" bash -c 'source "$$HAKU_ROOT/runtime/lib/log.sh" && source "$$HAKU_ROOT/runtime/helper/settings.sh" && setting runtime.paths.rf_dotfiles_dir')
HAKU_CHEZMOI_CONFIG ?= $(HOME)/.config/chezmoi/haku.toml
HAKU_CHEZMOI_STATE ?= $(HOME)/.config/chezmoi/haku-state.boltdb
DRY_RUN ?= 0

.PHONY: help-install preflight install

# ═══════════════════════════════════════════════════════════════
# 📦 HELP-INSTALL - Show the install target
# ═══════════════════════════════════════════════════════════════
help-install: ## Show the install target
	@printf "\n"
	@printf "$(CYAN)📦 Install targets$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make install              Run the Omarchy preflight, then apply haku chezmoi and the full rf-dotfiles apply\n"
	@printf "\n  Set DRY_RUN=1 to preview without modifying the home.\n"
	@printf "\n$(GREEN)  ✓ done$(NC)\n"
	@printf "\n$(YELLOW)📋 Quick Actions:$(NC)\n"
	@printf "$(DIM)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  • apply both sources: $(BLUE)make install$(NC)\n"
	@printf "  • preview safely: $(BLUE)make install DRY_RUN=1$(NC)\n\n"

# ═══════════════════════════════════════════════════════════════
# 🛫 PREFLIGHT - Run the Omarchy update as the Omarchy user
# ═══════════════════════════════════════════════════════════════
preflight: ## Run the Omarchy update as the configured Omarchy user
	@DRY_RUN="$(DRY_RUN)" "$(CURDIR)/runtime/scripts/preflight.sh"

# ═══════════════════════════════════════════════════════════════
# 📦 INSTALL - Apply haku first, then rf-dotfiles
# ═══════════════════════════════════════════════════════════════
install: preflight ## Apply haku chezmoi, then the full rf-dotfiles apply
	@CHEZMOI_BIN="$(CHEZMOI_BIN)" \
	HAKU_SOURCE_DIR="$(HAKU_SOURCE_DIR)" \
	RF_DOTFILES_DIR="$(RF_DOTFILES_DIR)" \
	HAKU_CHEZMOI_CONFIG="$(HAKU_CHEZMOI_CONFIG)" \
	HAKU_CHEZMOI_STATE="$(HAKU_CHEZMOI_STATE)" \
	DRY_RUN="$(DRY_RUN)" \
	"$(CURDIR)/scripts/install.sh"
