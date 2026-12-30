#!/usr/bin/env bash
# Stage 0.3 of onboarding: pre-install fork audit and upstream sync via the
# installed forkhub duo. Package installation and /etc/forkhub/repos.d
# permissions belong to the duo (robert-flo/aur-forkhub-arch, stage 00-duos);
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

# In dry-run, missing tools are reported as a pending change instead of
# aborting so the full dry-run report finishes.
check_forkhub_tools_dry_run() {
  local missing=false

  if ! bootstrap_bin_available "$FORKHUB_BIN"; then
    log_change "Falta forkhub en ${FORKHUB_BIN} (etapa 00-duos); no se pudo verificar la flota de forks (dry-run)."
    missing=true
  fi

  if ! bootstrap_bin_available "$BOOTSTRAP_GH_BIN"; then
    log_change "Falta GitHub CLI (${BOOTSTRAP_GH_BIN}) (etapa 0.2a); no se pudo verificar la flota de forks (dry-run)."
    missing=true
  fi

  if [[ $missing == "true" ]]; then
    CHANGES=$((CHANGES + 1))
    return 1
  fi
  return 0
}

# Parses the last structured summary line emitted by forkhub sync-upstream:
#   synced=N failed=M behind=K
# Prints "N M K" on stdout, or returns 1 if no matching line is present.
parse_forkhub_summary() {
  local output="$1"
  local line=""
  local found=false
  local synced=0 failed=0 behind=0

  while IFS= read -r line; do
    if [[ $line =~ ^synced=([0-9]+)[[:space:]]+failed=([0-9]+)[[:space:]]+behind=([0-9]+)$ ]]; then
      synced="${BASH_REMATCH[1]}"
      failed="${BASH_REMATCH[2]}"
      behind="${BASH_REMATCH[3]}"
      found=true
    fi
  done <<< "$output"

  if [[ $found != "true" ]]; then
    return 1
  fi
  printf '%s %s %s\n' "$synced" "$failed" "$behind"
}

# sync_forkhub_upstream audits and synchronizes the fork fleet against
# upstream in a single pass using the forkhub contract documented in
# robert-flo/aur-forkhub. Only --skip-fork-sync / HAKU_SKIP_FORK_SYNC skips
# execution; in DRY_RUN it verifies tools and runs the read-only check flag.
# Missing tools or
# unauthenticated gh abort fail-fast outside dry-run, while forkhub command
# failures or failed>0 are logged as warnings and do not stop onboarding.
sync_forkhub_upstream() {
  local output="" status=0 summary=""
  local synced=0 failed=0 behind=0
  local has_summary=false
  local -a args=()

  if [[ $SKIP_FORK_SYNC == "true" ]]; then
    log_info "Omitiendo auditoría y sincronización previa de forks (--skip-fork-sync / HAKU_SKIP_FORK_SYNC)."
    return 0
  fi

  if [[ $DRY_RUN == "true" ]]; then
    if ! check_forkhub_tools_dry_run; then
      return 0
    fi

    args=("${FORKHUB_SYNC_ARGS[@]}" "$FORKHUB_CHECK_FLAG")
    output="$(as_invoker_forkhub "$FORKHUB_BIN" "${args[@]}")" || status=$?
    if [[ -n $output ]]; then
      printf '%s\n' "$output"
    fi

    if summary="$(parse_forkhub_summary "$output")"; then
      read -r synced failed behind <<< "$summary"
      has_summary=true
    fi

    if ((status != 0)) || [[ $has_summary != "true" ]] || ((failed > 0)); then
      if [[ $has_summary == "true" ]]; then
        log_warn "forkhub ${args[*]} devolvió exit ${status} (synced=${synced} failed=${failed} behind=${behind}); no se pudo completar la verificación en dry-run."
      else
        log_warn "forkhub ${args[*]} devolvió exit ${status} sin resumen estructurado; no se pudo completar la verificación en dry-run."
      fi
      return 0
    fi

    if ((behind > 0)); then
      log_info "[DRY-RUN] Hay ${behind} fork(s) detrás de upstream; se sincronizarían con ${FORKHUB_BIN} ${FORKHUB_SYNC_ARGS[*]}."
    else
      log_ok "[✓] [DRY-RUN] la flota de forks está al día con upstream (behind=0)."
    fi
    return 0
  fi

  require_forkhub_tools

  if ! as_invoker_forkhub "$BOOTSTRAP_GH_BIN" auth status > /dev/null 2>&1; then
    log_err "GitHub CLI no autenticado para '${INVOKING_USER}'. 'git-setup' debió configurarlo en la etapa 0.2a."
    log_err "Ejecutá '${BOOTSTRAP_GIT_SETUP_BIN} ${BOOTSTRAP_GIT_SETUP_SUBCOMMAND}' (o '${BOOTSTRAP_GH_BIN} auth login -h github.com') y relanzá la instalación."
    exit 1
  fi

  log_info "Auditando y sincronizando forks contra upstream antes de la instalación..."
  args=("${FORKHUB_SYNC_ARGS[@]}")
  output="$(as_invoker_forkhub "$FORKHUB_BIN" "${args[@]}")" || status=$?
  if [[ -n $output ]]; then
    printf '%s\n' "$output"
  fi

  if summary="$(parse_forkhub_summary "$output")"; then
    read -r synced failed behind <<< "$summary"
    has_summary=true
    if ((synced > 0)); then
      CHANGES=$((CHANGES + synced))
    fi
  fi

  if ((status != 0)) || [[ $has_summary != "true" ]] || ((failed > 0)); then
    if [[ $has_summary == "true" ]]; then
      log_warn "forkhub ${args[*]} devolvió exit ${status} (synced=${synced} failed=${failed} behind=${behind}); el onboarding continúa porque la sincronización de forks es no fatal."
    else
      log_warn "forkhub ${args[*]} devolvió exit ${status} sin resumen estructurado; el onboarding continúa porque la sincronización de forks es no fatal."
    fi
    log_warn "La sincronización previa de forks terminó con advertencias; revisá la salida anterior."
  else
    log_ok "[✓] ya la flota de forks fue verificada y sincronizada contra upstream."
  fi
}
