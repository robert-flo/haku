# ═══════════════════════════════════════════════════════════════════════════
# 🌐 BROWSER FLAGS — Evidence harness for Chromium-family & Electron apps
# ═══════════════════════════════════════════════════════════════════════════

BROWSER_BENCH_DIR ?= $(CURDIR)/tools/browser-bench
BROWSER_FLAGS_DIR ?= $(CURDIR)/dotfiles/packs/30-apps/dot_config
BROWSER_BIN       ?=
BROWSER_FLAGS     ?= $(BROWSER_FLAGS_DIR)/chrome-flags.conf
BROWSER_LABEL     ?= $(notdir $(BROWSER_FLAGS))
BENCH_ARGS        ?=

ELECTRON_APP      ?= code
ELECTRON_ARGS     ?=

.PHONY: help-browser browser-bench browser-flags-check browser-flags-check-all electron-bench

help-browser: ## Show browser flag evidence targets
	@printf "\n$(CYAN)🌐 Browser Flags$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make browser-flags-check      Check every flag of BROWSER_FLAGS exists in BROWSER_BIN\n"
	@printf "  make browser-flags-check-all  Check every Chromium-family flag file against its installed binary\n"
	@printf "  make browser-bench            Measure BROWSER_FLAGS in a temp profile (opens windows ~60 s)\n"
	@printf "  make electron-bench           Measure an Electron/CEF app via its wrapper (opens window ~30 s)\n"

browser-flags-check: ## Check that each flag in BROWSER_FLAGS exists in BROWSER_BIN
	@set -euo pipefail; \
	if [ "$(DRY_RUN)" = "1" ]; then \
		printf "  ▶ [dry-run] $(BROWSER_BENCH_DIR)/browser-flags-bench check-flags $(if $(BROWSER_BIN),-b $(BROWSER_BIN)) -f $(BROWSER_FLAGS)\n"; \
	else \
		"$(BROWSER_BENCH_DIR)/browser-flags-bench" check-flags $(if $(BROWSER_BIN),-b "$(BROWSER_BIN)") -f "$(BROWSER_FLAGS)"; \
	fi

BROWSER_CHECKS := chrome-flags.conf:/opt/google/chrome/chrome \
	chrome-flags.conf:/opt/google/chrome-beta/chrome \
	chromium-flags.conf.tmpl:/usr/lib/chromium/chromium \
	microsoft-edge-stable-flags.conf:/opt/microsoft/msedge/msedge \
	brave-origin-flags.conf:/opt/brave-origin-bin/brave

browser-flags-check-all: ## Check every browser's flag file against its installed binary
	@set -euo pipefail; \
	if [ "$(DRY_RUN)" = "1" ]; then \
		printf "  ▶ [dry-run] check-flags for: $(BROWSER_CHECKS)\n"; \
	else \
		tmp="$$(mktemp -d)"; trap 'rm -rf "$$tmp"' EXIT; rc=0; \
		for pair in $(BROWSER_CHECKS); do \
			file="$(BROWSER_FLAGS_DIR)/$${pair%%:*}"; bin="$${pair#*:}"; \
			[ -x "$$bin" ] || { printf "  - skip %s (no %s)\n" "$${pair%%:*}" "$$bin"; continue; }; \
			flags="$$file"; \
			case "$$file" in *.tmpl) \
				flags="$$tmp/$$(basename "$${file%.tmpl}")"; \
				chezmoi execute-template < "$$file" > "$$flags" || { rc=1; continue; }; \
			;; esac; \
			"$(BROWSER_BENCH_DIR)/browser-flags-bench" check-flags -b "$$bin" -f "$$flags" || rc=1; \
		done; \
		exit $$rc; \
	fi

browser-bench: ## Measure BROWSER_FLAGS (decode, CPU H.264/VP9, typing, stability) in a temp profile
	@set -euo pipefail; \
	if [ "$(DRY_RUN)" = "1" ]; then \
		printf "  ▶ [dry-run] $(BROWSER_BENCH_DIR)/browser-flags-bench $(if $(BROWSER_BIN),-b $(BROWSER_BIN)) -f $(BROWSER_FLAGS) -l $(BROWSER_LABEL) $(BENCH_ARGS)\n"; \
	else \
		"$(BROWSER_BENCH_DIR)/browser-flags-bench" $(if $(BROWSER_BIN),-b "$(BROWSER_BIN)") -f "$(BROWSER_FLAGS)" -l "$(BROWSER_LABEL)" $(BENCH_ARGS); \
	fi

electron-bench: ## Measure ELECTRON_APP (flags read, native Wayland, typing, CPU) via its real wrapper
	@set -euo pipefail; \
	if [ "$(DRY_RUN)" = "1" ]; then \
		printf "  ▶ [dry-run] $(BROWSER_BENCH_DIR)/electron-flags-bench -a $(ELECTRON_APP) $(ELECTRON_ARGS)\n"; \
	else \
		"$(BROWSER_BENCH_DIR)/electron-flags-bench" -a "$(ELECTRON_APP)" $(ELECTRON_ARGS); \
	fi
