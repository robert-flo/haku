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
	@printf "\n$(CYAN)══════════════════════════════════════════════════════════════════════════$(NC)\n"
	@printf "$(CYAN)  🩺 Diagnóstico Unificado — haku$(NC)\n"
	@printf "$(CYAN)══════════════════════════════════════════════════════════════════════════$(NC)\n"
	@printf "\n$(CYAN)==> [1/7] Nyxuri Shell & Plugins...$(NC)\n"
	@sudo -u nyxuri nyxuri doctor 2>/dev/null || printf "  $(YELLOW)[!] nyxuri doctor no disponible o falló$(NC)\n"
	@printf "\n$(CYAN)==> [2/7] Clavis Shell & Key-CLI...$(NC)\n"
	@key doctor 2>/dev/null || sudo key doctor 2>/dev/null || printf "  $(YELLOW)[!] key doctor no disponible$(NC)\n"
	@printf "\n$(CYAN)==> [3/7] Display Manager y Sesiones Wayland...$(NC)\n"
	@systemctl is-enabled --quiet sddm && printf "  $(GREEN)[✓] SDDM habilitado$(NC)\n" || printf "  $(YELLOW)[!] SDDM no está habilitado$(NC)\n"
	@if [ "$$(systemctl is-enabled greetd 2>/dev/null)" = "masked" ]; then printf "  $(GREEN)[✓] greetd enmascarado$(NC)\n"; else printf "  $(RED)[✗] greetd NO enmascarado$(NC)\n"; fi
	@printf "  Sesiones en /usr/share/wayland-sessions:\n"
	@ls -1 /usr/share/wayland-sessions 2>/dev/null | sed 's/^/    - /' || true
	@printf "\n$(CYAN)==> [4/7] Entorno Java y Android SDK...$(NC)\n"
	@printf "  Java default: %s\n" "$$(archlinux-java get 2>/dev/null || echo 'No detectado')"
	@printf "  ADB version:  %s\n" "$$(adb version 2>/dev/null | head -n1 || echo 'No detectado')"
	@printf "  ANDROID_HOME: %s\n" "$${ANDROID_HOME:-/opt/android-sdk}"
	@printf "\n$(CYAN)==> [5/7] Integridad de Sudoers y Permisos /z...$(NC)\n"
	@sudo visudo -c >/dev/null 2>&1 && printf "  $(GREEN)[✓] Sudoers íntegro (visudo -c OK)$(NC)\n" || printf "  $(RED)[✗] Error en sintaxis de sudoers$(NC)\n"
	@getfacl /z 2>/dev/null | grep -q "default:group:wheel:rwx" && printf "  $(GREEN)[✓] /z: ACLs herencia wheel activas$(NC)\n" || printf "  $(YELLOW)[!] ACLs de /z incompletas$(NC)\n"
	@printf "\n$(CYAN)==> [6/7] Perfiles, Packs y Manifiesto de Paquetes SSoT (haku)...$(NC)\n"
	@[[ -f "$(CURDIR)/dotfiles/.chezmoidata/profiles.yaml" ]] && printf "  $(GREEN)[✓] profiles.yaml PRESENTE (%s usuarios declarados)$(NC)\n" "$$(yq '.profiles.users | length' "$(CURDIR)/dotfiles/.chezmoidata/profiles.yaml")" || printf "  $(RED)[✗] profiles.yaml no encontrado$(NC)\n"
	@[[ -f "$(CURDIR)/assets/packages.json" ]] && printf "  $(GREEN)[✓] assets/packages.json PRESENTE (%s paquetes oficiales)$(NC)\n" "$$(jq '.packages.official | length' "$(CURDIR)/assets/packages.json")" || printf "  $(RED)[✗] assets/packages.json no encontrado$(NC)\n"
	@command -v chezmoi >/dev/null && printf "  $(GREEN)[✓] chezmoi: %s$(NC)\n" "$$(chezmoi --version | head -n1)" || printf "  $(RED)[✗] chezmoi no encontrado$(NC)\n"
	@printf "\n$(CYAN)==> [7/7] Timers del Sistema...$(NC)\n"
	@systemctl list-timers --no-pager | grep -E "forkhub|synchub|z-perms|android" || true
endif
