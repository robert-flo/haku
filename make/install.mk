# ═══════════════════════════════════════════════════════════════
# 📦 INSTALL — Apply haku chezmoi, then rf-dotfiles
# ═══════════════════════════════════════════════════════════════
# 🎯 Purpose: Orchestrate both chezmoi sources from haku.
#    haku is applied first, with its own config and state.
#    rf-dotfiles is applied afterwards with its full daily apply.
#    If both sources own the same destination file or symlink,
#    install stops before either apply.
#
#   make install            Apply haku (padre) + rf-dotfiles (alias de install-padre)
#   make install-padre      Apply haku as PADRE + rf-dotfiles
#   make install-hija       Apply haku as HIJA + rf-dotfiles
#   make install-as         Run make install as USER=<local-user> (bare-metal E2E)
#   make install-alexsh     Converge only the alexsh profile (--alexsh-only)
#   make install-clavis     Run full make install for the niri user
#   make install-clavis-fast Converge only Clavis + Niri (--clavis-only)
#   make install-haku       Run make install for the niri-haku user (Haku Shell)
#   make converge           Run opt-in workstation-converge layers 01-07
#   make audit              Dry-run audit of opt-in layers 01-07
#   make test-idempotence   Verify strict dry-run idempotency and harmlessness
#   make regen-user         Regenerate USER=<u> home safely (no /etc/skel, keeps UID/GID)
#   make regen-test-users   Regenerate all disposable_users from workstation.yaml
#   make install DRY_RUN=1  Preview without modifying the home

CHEZMOI_BIN ?= chezmoi
HAKU_SOURCE_DIR ?= $(CURDIR)
HAKU_CHEZMOI_CONFIG ?= $(HOME)/.config/chezmoi/haku.toml
HAKU_CHEZMOI_STATE ?= $(HOME)/.config/chezmoi/haku-state.boltdb
DRY_RUN ?= 0

.PHONY: help-install preflight install install-padre install-hija install-as install-alexsh install-clavis install-clavis-fast install-haku converge audit test-idempotence regen-user regen-test-users

# ═══════════════════════════════════════════════════════════════
# 📦 HELP-INSTALL - Show the install targets
# ═══════════════════════════════════════════════════════════════
help-install: ## Show the install targets
	@printf "\n"
	@printf "$(CYAN)📦 Install targets$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make install              Alias of make install-padre (PADRE role + rf-dotfiles)\n"
	@printf "  make install-padre        Run preflight, apply haku as PADRE, then rf-dotfiles\n"
	@printf "  make install-hija         Run preflight, apply haku as HIJA, then rf-dotfiles\n"
	@printf "  make install-as           Run make install as USER=<local-user> (bare-metal E2E)\n"
	@printf "  make install-alexsh       Converge only the alexsh profile (--alexsh-only)\n"
	@printf "  make install-clavis       Run full make install for the niri user\n"
	@printf "  make install-clavis-fast  Converge only Clavis + Niri (--clavis-only)\n"
	@printf "  make install-haku         Run make install for the niri-haku user (Haku Shell)\n"
	@printf "  make converge             Run opt-in workstation-converge layers 01-07\n"
	@printf "  make audit                Dry-run audit of opt-in layers 01-07\n"
	@printf "  make test-idempotence     Verify strict dry-run idempotency and harmlessness\n"
	@printf "  make regen-user           Regenerate USER=<u> home safely (keeps UID/GID)\n"
	@printf "  make regen-test-users     Regenerate all disposable_users from workstation.yaml\n"
	@printf "\n  Set DRY_RUN=1 to preview without modifying the home.\n"
	@printf "\n$(GREEN)  ✓ done$(NC)\n"
	@printf "\n$(YELLOW)📋 Quick Actions:$(NC)\n"
	@printf "$(DIM)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  • install padre:  $(BLUE)make install$(NC) (or $(BLUE)make install-padre$(NC))\n"
	@printf "  • install hija:   $(BLUE)make install-hija$(NC)\n"
	@printf "  • preview safely: $(BLUE)make install DRY_RUN=1$(NC)\n\n"

# ═══════════════════════════════════════════════════════════════
# 🛫 PREFLIGHT - Run the Omarchy update as the Omarchy user
# ═══════════════════════════════════════════════════════════════
preflight: ## Run the Omarchy update as the configured Omarchy user
	@DRY_RUN="$(DRY_RUN)" "$(CURDIR)/runtime/scripts/preflight.sh"

# ═══════════════════════════════════════════════════════════════
# 📦 INSTALL - Replicate workstation make install / install-hija
# ═══════════════════════════════════════════════════════════════
install: install-padre ## Alias of install-padre (matches workstation)

install-padre: preflight ## Apply haku chezmoi as PADRE, then the full rf-dotfiles apply
	@HAKU_ROLE=padre \
	CHEZMOI_BIN="$(CHEZMOI_BIN)" \
	HAKU_SOURCE_DIR="$(HAKU_SOURCE_DIR)" \
	RF_DOTFILES_DIR="$(RF_DOTFILES_DIR)" \
	HAKU_CHEZMOI_CONFIG="$(HAKU_CHEZMOI_CONFIG)" \
	HAKU_CHEZMOI_STATE="$(HAKU_CHEZMOI_STATE)" \
	DRY_RUN="$(DRY_RUN)" \
	"$(CURDIR)/scripts/install.sh"

install-hija: preflight ## Apply haku chezmoi as HIJA, then the full rf-dotfiles apply
	@HAKU_ROLE=hija \
	CHEZMOI_BIN="$(CHEZMOI_BIN)" \
	HAKU_SOURCE_DIR="$(HAKU_SOURCE_DIR)" \
	RF_DOTFILES_DIR="$(RF_DOTFILES_DIR)" \
	HAKU_CHEZMOI_CONFIG="$(HAKU_CHEZMOI_CONFIG)" \
	HAKU_CHEZMOI_STATE="$(HAKU_CHEZMOI_STATE)" \
	DRY_RUN="$(DRY_RUN)" \
	"$(CURDIR)/scripts/install.sh"

# Run the full installer as another local user without inheriting the caller's
# git directory or graphical display sockets.
# Usage: make install-as USER=niri-classic [SKIP_PREFLIGHT=1] [SKIP_FORK_SYNC=1]
install-as: ## Run make install as USER=<local-user> with clean D-Bus/runtime env
	@test -n "$(USER)" || { printf "$(RED)USER is required (e.g. make install-as USER=niri-classic)$(NC)\n"; exit 1; }
	@uid="$$(id -u "$(USER)")" && \
	cd / && sudo -u "$(USER)" -H env \
		-u DISPLAY -u WAYLAND_DISPLAY \
		$(if $(filter 1,$(SKIP_PREFLIGHT)),RF_SKIP_PREFLIGHT=true,) \
		$(if $(filter 1,$(SKIP_FORK_SYNC)),HAKU_SKIP_FORK_SYNC=1,) \
		XDG_RUNTIME_DIR="/run/user/$$uid" \
		DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$$uid/bus" \
		$(MAKE) -C "$(CURDIR)" DRY_RUN="$(DRY_RUN)" install

# Regenerate a user's home safely without /etc/skel (preserves UID/GID).
# Usage: make regen-user USER=<u> [FORCE=1] [DRY_RUN=1] [SKIP_BUILDS=1]
regen-user: ## Regenerate USER=<u> home via workstation-regen-user
	@test -n "$(USER)" || { printf "$(RED)USER is required (e.g. make regen-user USER=niri-test)$(NC)\n"; exit 1; }
	@DRY_RUN="$(if $(filter 1 true,$(DRY_RUN)),true,false)" \
	FORCE="$(FORCE)" \
	SKIP_BUILDS="$(SKIP_BUILDS)" \
	"$(CURDIR)/runtime/scripts/regen.sh" "$(USER)"

# Regenerate all disposable users configured in workstation.yaml.
# Usage: make regen-test-users [DRY_RUN=1] [SKIP_BUILDS=1]
regen-test-users: ## Regenerate disposable_users batch via workstation-regen-user
	@DRY_RUN="$(if $(filter 1 true,$(DRY_RUN)),true,false)" \
	SKIP_BUILDS="$(SKIP_BUILDS)" \
	"$(CURDIR)/runtime/scripts/regen.sh" --batch

# Run opt-in workstation-converge layers 01-07 directly (without chezmoi apply).
converge: ## Run opt-in workstation-converge layers 01-07
	@DRY_RUN="$(if $(filter 1 true,$(DRY_RUN)),true,false)" \
	"$(CURDIR)/runtime/scripts/converge-layers.sh"

audit: ## Dry-run audit of opt-in workstation-converge layers 01-07
	@$(MAKE) --no-print-directory converge DRY_RUN=1

test-idempotence: ## Verify strict dry-run idempotency and harmlessness
	@bash "$(CURDIR)/tests/cases/test-idempotencia.sh"

install-alexsh: ## Converge only the alexsh profile via workstation-converge --alexsh-only
	@sudo workstation-converge --alexsh-only --non-interactive $(if $(filter 1 true,$(DRY_RUN)),--dry-run,)

install-clavis: ## Run full make install for the niri user
	@$(MAKE) --no-print-directory install-as USER=niri DRY_RUN="$(DRY_RUN)"

install-clavis-fast: ## Converge only Clavis + Niri via workstation-converge --clavis-only
	@sudo workstation-converge --clavis-only --non-interactive $(if $(filter 1 true,$(DRY_RUN)),--dry-run,)

# Transitional target matching workstation/make/install.mk (Haku Shell in /opt/clavis-haku).
install-haku: ## Run make install for the niri-haku user (Haku Shell)
	@$(MAKE) --no-print-directory install-as USER=niri-haku DRY_RUN="$(DRY_RUN)"
