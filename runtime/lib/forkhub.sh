#!/usr/bin/env bash
# Stage 0.3 of onboarding: pre-install fork audit and upstream sync via the
# installed forkhub duo. Package installation and /etc/forkhub/repos.d
# permissions belong to the duo (haku-os/aur-forkhub-arch, stage 00-duos);
# haku only orchestrates the command.

set -Eeuo pipefail

# Runs a command as the invoking user with FORKHUB_CONF_DIR pointing at the
# configured fleet directory. Reuses as_invoker so root under sudo drops back
# to INVOKING_USER with USER_HOME.
as_invoker_forkhub() {
  as_invoker FORKHUB_CONF_DIR="$FORKHUB_REPOS_DIR" "$@"
}

# Verifies that the configured forkhub binary and GitHub CLI are available.
# Aborts with a clear message if either is missing: stage 00-duos installs
# forkhub and stage 0.2a ensures gh.
require_forkhub_tools() {
  if ! bootstrap_bin_available "$FORKHUB_BIN"; then
    log_err "No se encontró forkhub en ${FORKHUB_BIN}. Instalá el paquete forkhub (etapa 00-duos)."
    exit 1
  fi

  if ! bootstrap_bin_available "$BOOTSTRAP_GH_BIN"; then
    log_err "No se encontró GitHub CLI (${BOOTSTRAP_GH_BIN}). Instalalo antes de sincronizar forks (etapa 0.2a)."
    exit 1
  fi
}

# Runs one forkhub subcommand as INVOKING_USER without aborting onboarding on
# non-zero exit. Any failure is surfaced as a visible warning with the command
# and exit status.
run_forkhub_nonfatal() {
  local status=0

  as_invoker_forkhub "$FORKHUB_BIN" "$@" || status=$?
  if ((status != 0)); then
    log_warn "forkhub $* devolvió exit ${status}; el onboarding continúa porque la sincronización de forks es no fatal."
  fi
  return "$status"
}

# sync_forkhub_upstream audits and synchronizes the fork fleet against
# upstream. Only --skip-fork-sync and DRY_RUN skip execution; missing tools
# or unauthenticated gh abort fail-fast, while forkhub subcommand failures are
# logged as warnings and do not stop onboarding.
sync_forkhub_upstream() {
  local had_warning=false

  if [[ $SKIP_FORK_SYNC == "true" ]]; then
    log_info "Omitiendo auditoría y sincronización previa de forks (--skip-fork-sync)."
    return 0
  fi

  if [[ $DRY_RUN == "true" ]]; then
    log_info "[DRY-RUN] Se auditarían y sincronizarían los forks contra upstream mediante forkhub upstream y forkhub sync-upstream --all."
    return 0
  fi

  require_forkhub_tools

  if ! as_invoker_forkhub "$BOOTSTRAP_GH_BIN" auth status > /dev/null 2>&1; then
    log_err "GitHub CLI no autenticado para '${INVOKING_USER}'. 'git-setup' debió configurarlo en la etapa 0.2a."
    log_err "Ejecutá '${BOOTSTRAP_GIT_SETUP_BIN} ${BOOTSTRAP_GIT_SETUP_SUBCOMMAND}' (o '${BOOTSTRAP_GH_BIN} auth login -h github.com') y relanzá la instalación."
    exit 1
  fi

  log_info "Auditando y sincronizando forks contra upstream antes de la instalación..."
  run_forkhub_nonfatal upstream || had_warning=true
  run_forkhub_nonfatal sync-upstream --all || had_warning=true

  if [[ $had_warning == "true" ]]; then
    log_warn "La sincronización previa de forks terminó con advertencias; revisá la salida anterior."
  else
    log_ok "[✓] ya la flota de forks fue verificada y sincronizada contra upstream."
  fi
}
