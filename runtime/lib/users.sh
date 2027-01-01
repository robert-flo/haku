#!/usr/bin/env bash
# Stage 0.0a of onboarding (before sudoers): persistent user provisioning
# without /etc/skel, groups, and systemd linger. The convergence itself lives
# in the installed workstation-converge duo (--users-only). haku only
# orchestrates it with values from workstation.yaml.

set -Eeuo pipefail

# Runs workstation-converge --users-only with the given flags. A dry run
# executes without elevation; a real run elevates via as_root.
run_users_converge() {
  local -a command=("$WORKSTATION_CONVERGE_BIN" --users-only --non-interactive "$@")

  if [[ $DRY_RUN == "true" ]]; then
    "${command[@]}"
  else
    as_root "${command[@]}"
  fi
}

# converge_users <user>... converges persistent accounts, empty 0700 homes,
# required groups, and linger via workstation-converge --users-only.
# --check runs first without writing: exit 0 means converged (CHANGES stays);
# exit 1 means drift (CHANGES increments and apply runs unless DRY_RUN=true).
converge_users() {
  local -a flags=()
  local status=0

  if (($# == 0)); then
    log_ok "[✓] Sin usuarios adicionales configurados en workstation.yaml."
    return 0
  fi
  require_workstation_converge
  flags=(--admin-user "$INVOKING_USER" --users "$*")
  if ((${#DISPOSABLE_USERS[@]} > 0)); then
    flags+=(--disposable-users "${DISPOSABLE_USERS[*]}")
  fi
  if ((${#LINGER_USERS[@]} > 0)); then
    flags+=(--linger-users "${LINGER_USERS[*]}")
  fi

  run_users_converge "${flags[@]}" --check || status=$?
  if ((status == 0)); then
    log_ok "[✓] Usuarios ya están convergidos."
    return 0
  fi
  if ((status != 1)); then
    log_err "workstation-converge --users-only --check falló con exit $status."
    exit "$status"
  fi

  CHANGES=$((CHANGES + 1))
  if [[ $DRY_RUN == "true" ]]; then
    log_change "Usuarios tienen cambios pendientes (dry-run: no se aplican)."
    return 0
  fi
  log_change "Convergiendo usuarios vía workstation-converge --users-only..."
  run_users_converge "${flags[@]}"
}
