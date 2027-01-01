# ═══════════════════════════════════════════════════════════════
# 📦 INSTALL — Apply haku chezmoi and declarative user packs
# ═══════════════════════════════════════════════════════════════
# 🎯 Purpose: Orchestrate system convergence and user packs from haku.
#    haku applies Plano 1 (system/duos/packages/system-extras) and Plano 2
#    (modular packs driven by profiles.yaml).
#
#   make install            Apply haku (padre) + user packs (alias de install-padre)
#   make install-padre      Apply haku as PADRE + user packs
#   make install-hija       Apply haku as HIJA + user packs
#   make install-as         Run make install as USER=<local-user> (bare-metal E2E)
#   make install-alexsh     Converge only the alexsh profile (--alexsh-only)
#   make install-clavis     Run full make install for the niri user
#   make install-clavis-fast Converge only Clavis + Niri (--clavis-only)
#   make converge           Run configured workstation-converge layers
#   make audit              Dry-run audit of configured workstation-converge layers
#   make test-idempotence   Verify strict dry-run idempotency and harmlessness
#   make regen-user         Regenerate USER=<u> home safely (no /etc/skel, keeps UID/GID)
#   make regen-test-users   Regenerate all disposable users from profiles.yaml
#   make install DRY_RUN=1  Preview without modifying the system or homes

CHEZMOI_BIN ?= chezmoi
HAKU_SOURCE_DIR ?= $(CURDIR)
HAKU_CHEZMOI_CONFIG ?= $(HOME)/.config/chezmoi/haku.toml
HAKU_CHEZMOI_STATE ?= $(HOME)/.config/chezmoi/haku-state.boltdb
DRY_RUN ?= 0

.PHONY: help-install preflight install install-padre install-hija install-as install-alexsh install-clavis install-clavis-fast converge audit test-idempotence regen-user regen-test-users remove-user-init remove-user

# ═══════════════════════════════════════════════════════════════
# 📦 HELP-INSTALL - Show the install targets
# ═══════════════════════════════════════════════════════════════
help-install: ## Show the install targets
	@printf "\n"
	@printf "$(CYAN)📦 Install targets$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make install              Alias of make install-padre (PADRE role + user packs)\n"
	@printf "  make install-padre        Converge PADRE system + all enabled profiles\n"
	@printf "  make install-hija         Converge HIJA system + all enabled profiles\n"
	@printf "  make install-as           Run make install as USER=<local-user> (bare-metal E2E)\n"
	@printf "  make install-alexsh       Converge only the alexsh profile (--alexsh-only)\n"
	@printf "  make install-clavis       Run full make install for the niri user\n"
	@printf "  make install-clavis-fast  Converge only Clavis + Niri (--clavis-only)\n"
	@printf "  make converge             Run configured workstation-converge layers\n"
	@printf "  make audit                Dry-run audit of configured workstation-converge layers\n"
	@printf "  make test-idempotence     Verify strict dry-run idempotency and harmlessness\n"
	@printf "  make regen-user           Regenerate USER=<u> home safely (keeps UID/GID)\n"
	@printf "  make regen-test-users     Regenerate all disposable users from profiles.yaml\n"
	@printf "  make remove-user-init     Set the independent removal password (interactive)\n"
	@printf "  make remove-user USER=<u> Remove a local account and its home (interactive)\n"
	@printf "\n  Set DRY_RUN=1 to preview install without modifying the system or homes.\n"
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

install-padre install-hija: export HAKU_NON_INTERACTIVE := 1
install-padre install-hija: export GIT_TERMINAL_PROMPT := 0

install-padre: preflight ## Apply haku chezmoi as PADRE + declarative user packs
	@HAKU_ROLE=padre \
	CHEZMOI_BIN="$(CHEZMOI_BIN)" \
	HAKU_SOURCE_DIR="$(HAKU_SOURCE_DIR)" \
	HAKU_CHEZMOI_CONFIG="$(HAKU_CHEZMOI_CONFIG)" \
	HAKU_CHEZMOI_STATE="$(HAKU_CHEZMOI_STATE)" \
	DRY_RUN="$(DRY_RUN)" \
	"$(CURDIR)/scripts/install.sh"

install-hija: preflight ## Apply haku chezmoi as HIJA + declarative user packs
	@HAKU_ROLE=hija \
	CHEZMOI_BIN="$(CHEZMOI_BIN)" \
	HAKU_SOURCE_DIR="$(HAKU_SOURCE_DIR)" \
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

# Regenerate all disposable users configured in profiles.yaml.
# Usage: make regen-test-users [DRY_RUN=1] [SKIP_BUILDS=1]
regen-test-users: ## Regenerate disposable_users batch via workstation-regen-user
	@DRY_RUN="$(if $(filter 1 true,$(DRY_RUN)),true,false)" \
	SKIP_BUILDS="$(SKIP_BUILDS)" \
	"$(CURDIR)/runtime/scripts/regen.sh" --batch

remove-user-init: ## Initialize the independent removal password
	@bash "$(CURDIR)/runtime/scripts/remove-user.sh" init

remove-user: ## Remove a local account and its home after authentication and confirmation
	@if [[ "$(origin USER)" != "command line" ]]; then printf 'Usage: make remove-user USER=<usuario>\n' >&2; exit 1; fi
	@bash "$(CURDIR)/runtime/scripts/remove-user.sh" remove "$${USER}"

# Run the configured workstation-converge layers directly (without chezmoi apply).
converge: ## Run configured workstation-converge layers
	@DRY_RUN="$(if $(filter 1 true,$(DRY_RUN)),true,false)" \
	"$(CURDIR)/runtime/scripts/converge-layers.sh"

audit: ## Dry-run audit of configured workstation-converge layers
	@$(MAKE) --no-print-directory converge DRY_RUN=1

test-idempotence: ## Verify strict dry-run idempotency and harmlessness
	@bash "$(CURDIR)/tests/cases/test-idempotencia.sh"

install-alexsh: ## Converge only the alexsh profile via workstation-converge --alexsh-only
	@sudo workstation-converge --alexsh-only --non-interactive $(if $(filter 1 true,$(DRY_RUN)),--dry-run,)

install-clavis: ## Run full make install for the niri user
	@$(MAKE) --no-print-directory install-as USER=niri DRY_RUN="$(DRY_RUN)"

install-clavis-fast: ## Converge only Clavis + Niri via workstation-converge --clavis-only
	@sudo workstation-converge --clavis-only --non-interactive $(if $(filter 1 true,$(DRY_RUN)),--dry-run,)
