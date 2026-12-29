#!/usr/bin/env bash
# Stage 0.1 of onboarding: sudoers. The convergence itself lives in the
# installed workstation-converge duo (--sudoers-only): %wheel precedence and
# the NOPASSWD rules per user. haku only orchestrates it: it passes the users
# and the sudoers directory from workstation.yaml and never writes a rule itself.

set -Eeuo pipefail

require_workstation_converge() {
  if [[ ! -x $WORKSTATION_CONVERGE_BIN ]]; then
    log_err "No se encontró workstation-converge en $WORKSTATION_CONVERGE_BIN. Instalá el paquete workstation-converge (dúo aur-workstation-converge-arch)."
    exit 1
  fi
}

# Runs workstation-converge --sudoers-only with the given flags. A dry run
# stays with the invoking user, because the duo reads an unreadable sudoers
# directory through sudo -n; a real run needs root.
run_sudoers_converge() {
  local -a command=("$WORKSTATION_CONVERGE_BIN" --sudoers-only --non-interactive "$@")

  if [[ $DRY_RUN == "true" ]]; then
    "${command[@]}"
  else
    as_root "${command[@]}"
  fi
}

# converge_sudoers <user>... converges the rules for those users in SUDOERS_D.
# The duo skips root and accounts that do not exist yet. --check finds the
# drift first, without writing: exit 0 means converged and CHANGES stays; exit
# 1 means drift, so CHANGES grows by one and the duo applies it unless this is
# a dry run. Any other exit aborts.
converge_sudoers() {
  local -a flags=()
  local status=0

  if (($# == 0)); then
    log_err "converge_sudoers necesita al menos un usuario."
    exit 1
  fi
  require_workstation_converge
  flags=(--admin-user "$INVOKING_USER" --users "$*" --sudoers-dir "$SUDOERS_D")

  run_sudoers_converge "${flags[@]}" --check || status=$?
  if ((status == 0)); then
    log_ok "[✓] sudoers ya está convergido en $SUDOERS_D."
    return 0
  fi
  if ((status != 1)); then
    log_err "workstation-converge --sudoers-only --check falló con exit $status."
    exit "$status"
  fi

  CHANGES=$((CHANGES + 1))
  if [[ $DRY_RUN == "true" ]]; then
    log_change "sudoers tiene cambios pendientes en $SUDOERS_D (dry-run: no se aplican)."
    return 0
  fi
  log_change "Convergiendo sudoers en $SUDOERS_D..."
  run_sudoers_converge "${flags[@]}"
}
