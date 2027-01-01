# ═══════════════════════════════════════════════════════════════════════════
# 🩺 DOCTOR — Diagnóstico unificado integral (7 comprobaciones)
# ═══════════════════════════════════════════════════════════════════════════

.PHONY: doctor help-doctor

help-doctor: ## Show system doctor targets
	@printf "\n$(CYAN)🩺 Doctor targets$(NC)\n"
	@printf "$(CYAN)────────────────────────────────────────────────────────────────────────────────$(NC)\n"
	@printf "  make doctor               Diagnóstico integral (Nyxuri, Clavis, SDDM, Java/Android, Sudoers, Dotfiles, Timers)\n"

doctor: ## [Diagnóstico] Diagnóstico unificado integral (Nyxuri, Clavis, Sudoers, Display)
ifeq ($(DRY_RUN),1)
	@echo "  ▶ [dry-run] Ejecutaría 7 comprobaciones (Nyxuri, Clavis/Key-CLI, SDDM/greetd, Java/Android, Sudoers//z, Dotfiles/Chezmoi, Timers)"
else
	@set -euo pipefail; \
	errors=0; \
	printf "\n$(CYAN)══════════════════════════════════════════════════════════════════════════$(NC)\n"; \
	printf "$(CYAN)  🩺 Diagnóstico Unificado — haku$(NC)\n"; \
	printf "$(CYAN)══════════════════════════════════════════════════════════════════════════$(NC)\n"; \
	printf "\n$(CYAN)==> [1/7] Nyxuri Shell & Plugins...$(NC)\n"; \
	sudo -u nyxuri nyxuri doctor 2>/dev/null || printf "  $(YELLOW)[!] nyxuri doctor no disponible o falló$(NC)\n"; \
	printf "\n$(CYAN)==> [2/7] Clavis Shell & Key-CLI...$(NC)\n"; \
	key doctor 2>/dev/null || sudo key doctor 2>/dev/null || printf "  $(YELLOW)[!] key doctor no disponible$(NC)\n"; \
	printf "\n$(CYAN)==> [3/7] Display Manager y Sesiones Wayland...$(NC)\n"; \
	if systemctl is-enabled --quiet sddm; then printf "  $(GREEN)[✓] SDDM habilitado$(NC)\n"; else printf "  $(RED)[✗] SDDM no está habilitado$(NC)\n"; errors=$$((errors + 1)); fi; \
	if [ "$$(systemctl is-enabled greetd 2>/dev/null || true)" = "masked" ]; then printf "  $(GREEN)[✓] greetd enmascarado$(NC)\n"; else printf "  $(RED)[✗] greetd NO enmascarado$(NC)\n"; errors=$$((errors + 1)); fi; \
	printf "  Sesiones en /usr/share/wayland-sessions:\n"; \
	ls -1 /usr/share/wayland-sessions 2>/dev/null | sed 's/^/    - /' || true; \
	printf "\n$(CYAN)==> [4/7] Entorno Java y Android SDK...$(NC)\n"; \
	printf "  Java default: %s\n" "$$(archlinux-java get 2>/dev/null || echo 'No detectado')"; \
	printf "  ADB version:  %s\n" "$$(adb version 2>/dev/null | head -n1 || echo 'No detectado')"; \
	printf "  ANDROID_HOME: %s\n" "$${ANDROID_HOME:-/opt/android-sdk}"; \
	printf "\n$(CYAN)==> [5/7] Integridad de Sudoers y Permisos /z...$(NC)\n"; \
	if sudo visudo -c >/dev/null 2>&1; then printf "  $(GREEN)[✓] Sudoers íntegro (visudo -c OK)$(NC)\n"; else printf "  $(RED)[✗] Error en sintaxis de sudoers$(NC)\n"; errors=$$((errors + 1)); fi; \
	getfacl /z 2>/dev/null | grep -q "default:group:wheel:rwx" && printf "  $(GREEN)[✓] /z: ACLs herencia wheel activas$(NC)\n" || printf "  $(YELLOW)[!] ACLs de /z incompletas$(NC)\n"; \
	printf "\n$(CYAN)==> [6/7] Perfiles, Packs y Manifiesto de Paquetes SSoT (haku)...$(NC)\n"; \
	if [[ -f "$(CURDIR)/dotfiles/.chezmoidata/profiles.yaml" ]]; then \
		users="$$(HAKU_ROOT="$(CURDIR)" bash -c 'source "$(CURDIR)/runtime/lib/load.sh"; jq ".profiles.users | length" <<< "$$HAKU_CONFIG"')"; \
		printf "  $(GREEN)[✓] profiles.yaml PRESENTE (%s usuarios declarados)$(NC)\n" "$$users"; \
	else \
		printf "  $(RED)[✗] profiles.yaml no encontrado$(NC)\n"; errors=$$((errors + 1)); \
	fi; \
	if [[ -f "$(CURDIR)/assets/packages.json" ]]; then \
		printf "  $(GREEN)[✓] assets/packages.json PRESENTE (%s paquetes oficiales)$(NC)\n" "$$(jq '.packages.official | length' "$(CURDIR)/assets/packages.json")"; \
	else \
		printf "  $(RED)[✗] assets/packages.json no encontrado$(NC)\n"; errors=$$((errors + 1)); \
	fi; \
	if command -v chezmoi >/dev/null; then printf "  $(GREEN)[✓] chezmoi: %s$(NC)\n" "$$(chezmoi --version | head -n1)"; else printf "  $(RED)[✗] chezmoi no encontrado$(NC)\n"; errors=$$((errors + 1)); fi; \
	while IFS= read -r sym_path; do \
		sym=$${sym_path#"$(CURDIR)/"}; \
		target="$$(tr -d '\n' < "$$sym_path")"; \
		if [[ -e "$$target" ]]; then \
			printf "  $(GREEN)[✓] symlink:$(NC) %s -> %s\n" "$$sym" "$$target"; \
		else \
			printf "  $(YELLOW)[!] symlink destino ausente:$(NC) %s -> %s\n" "$$sym" "$$target"; \
		fi; \
	done < <(find "$(CURDIR)/dotfiles/packs" -name 'symlink_*' 2>/dev/null | sort); \
	printf "\n$(CYAN)==> [7/7] Timers del Sistema...$(NC)\n"; \
	for t in rf-night-shutdown.timer rf-night-guard.timer rf-night-warn15.timer rf-night-warn5.timer rf-gsr-block.timer omarchy-personal-update.timer; do \
		st="$$(systemctl is-enabled "$$t" 2>/dev/null || true)"; \
		if [[ "$$st" == "enabled" ]]; then \
			printf "  $(GREEN)[✓] %s habilitado$(NC)\n" "$$t"; \
		else \
			printf "  $(YELLOW)[!] %s no habilitado (%s)$(NC)\n" "$$t" "$${st:-ausente}"; \
		fi; \
	done; \
	systemctl list-timers --no-pager | grep -E "forkhub|synchub|z-perms|android|rf-night|rf-gsr|omarchy-personal" || true; \
	if (( errors > 0 )); then printf "\n$(RED)doctor: %s fallo(s) crítico(s)$(NC)\n" "$$errors"; exit 1; fi
endif
