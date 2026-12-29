#!/usr/bin/env bash
# Stage 2 of onboarding: the agent stack. haku enables the hourly timer that
# the rf-stack-update duo ships, then runs the install target of
# haku-subq-setup, which unlocks the user key inventory (it may ask for the age
# passphrase) and configures each SubQ harness. haku only orchestrates: it
# never writes a key, a harness config, or an updater rule itself.
#
# rf-stack-update looks for haku-subq-setup in RF_SUBQ_SETUP_DIR, so the
# checkout lives where stack.yaml says and the same variable overrides it.

set -Eeuo pipefail

# Both steps belong to the person at the keyboard: the timer is a user unit
# and the key inventory lives in that user's home.
require_invoking_user_session() {
  if is_root; then
    log_err "La etapa del stack corre como tu usuario, no como root: usá chezmoi apply o make install sin sudo."
    exit 1
  fi
}

# enable_stack_update_timer enables and starts STACK_UPDATE_TIMER unless it is
# already enabled and active.
enable_stack_update_timer() {
  require_invoking_user_session
  if systemctl --user is-enabled --quiet "$STACK_UPDATE_TIMER" &&
       systemctl --user is-active --quiet "$STACK_UPDATE_TIMER"; then
    log_ok "[✓] $STACK_UPDATE_TIMER ya está activo."
    return 0
  fi

  CHANGES=$((CHANGES + 1))
  if [[ $DRY_RUN == "true" ]]; then
    log_change "$STACK_UPDATE_TIMER no está activo (dry-run: no se activa)."
    return 0
  fi
  log_change "Activando $STACK_UPDATE_TIMER..."
  systemctl --user daemon-reload
  systemctl --user enable --now "$STACK_UPDATE_TIMER"
}

# ensure_subq_setup_checkout clones haku-subq-setup into SUBQ_SETUP_DIR when
# it is missing. An existing checkout (a clone or a worktree) is used as it is:
# haku never pulls or switches its branch.
ensure_subq_setup_checkout() {
  if git -C "$SUBQ_SETUP_DIR" rev-parse --is-inside-work-tree > /dev/null 2>&1; then
    log_ok "[✓] haku-subq-setup está en $SUBQ_SETUP_DIR."
    return 0
  fi
  if [[ -e $SUBQ_SETUP_DIR ]]; then
    log_err "$SUBQ_SETUP_DIR existe pero no es un checkout de git: movelo o definí RF_SUBQ_SETUP_DIR."
    exit 1
  fi

  CHANGES=$((CHANGES + 1))
  if [[ $DRY_RUN == "true" ]]; then
    log_change "Falta haku-subq-setup en $SUBQ_SETUP_DIR (dry-run: no se clona)."
    return 0
  fi
  log_change "Clonando $SUBQ_SETUP_REPO_URL en $SUBQ_SETUP_DIR..."
  mkdir -p -- "$(dirname -- "$SUBQ_SETUP_DIR")"
  git clone --quiet "$SUBQ_SETUP_REPO_URL" "$SUBQ_SETUP_DIR"
}

# run_subq_setup checks convergence with SUBQ_SETUP_CHECK_SCRIPT before
# running make SUBQ_SETUP_TARGET in the checkout. Exit 0 means converged;
# exit 1 reports drift and runs install (outside dry-run); exit >=2 aborts.
run_subq_setup() {
  require_invoking_user_session
  ensure_subq_setup_checkout
  if [[ $DRY_RUN == "true" ]] && ! git -C "$SUBQ_SETUP_DIR" rev-parse --is-inside-work-tree > /dev/null 2>&1; then
    return 0
  fi

  local check_path=""
  if [[ $SUBQ_SETUP_CHECK_SCRIPT == /* ]]; then
    check_path="$SUBQ_SETUP_CHECK_SCRIPT"
  else
    check_path="$SUBQ_SETUP_DIR/$SUBQ_SETUP_CHECK_SCRIPT"
  fi

  if [[ ! -f $check_path ]]; then
    log_err "No se encontró el chequeo de convergencia en $check_path."
    exit 2
  fi
  if [[ ! -x $check_path ]]; then
    log_err "El chequeo de convergencia en $check_path no es ejecutable."
    exit 2
  fi

  local check_output=""
  local check_rc=0
  check_output="$("$check_path" 2>&1)" || check_rc=$?

  if ((check_rc == 0)); then
    log_ok "[✓] haku-subq-setup ya está convergido."
    return 0
  fi

  if ((check_rc == 1)); then
    CHANGES=$((CHANGES + 1))
    if [[ -n $check_output ]]; then
      printf '%s\n' "$check_output"
    fi
    if [[ $DRY_RUN == "true" ]]; then
      log_change "haku-subq-setup tiene drift; ejecutaría make -C $SUBQ_SETUP_DIR $SUBQ_SETUP_TARGET (dry-run: no se ejecuta)."
      return 0
    fi
    log_change "Ejecutando make $SUBQ_SETUP_TARGET en $SUBQ_SETUP_DIR..."
    make -C "$SUBQ_SETUP_DIR" "$SUBQ_SETUP_TARGET"
    return 0
  fi

  if [[ -n $check_output ]]; then
    printf '%s\n' "$check_output" >&2
  fi
  log_err "Falló el chequeo de convergencia $check_path (exit $check_rc)."
  exit "$check_rc"
}
