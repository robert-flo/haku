#!/usr/bin/env bash
# Wrapper around the installed workstation-regen-user command (from the
# aur-workstation-converge duo, 0.2.0-6+). Reads INVOKING_USER and
# DISPOSABLE_USERS from workstation.yaml and elevates via as_root unless
# DRY_RUN=true.

set -Eeuo pipefail

REGEN_BIN="${WORKSTATION_REGEN_BIN:-/usr/bin/workstation-regen-user}"

_require_regen_bin() {
  if [[ ! -x $REGEN_BIN ]]; then
    log_err "No se encontró workstation-regen-user en $REGEN_BIN. Instalá workstation-converge >= 0.2.0-6."
    exit 1
  fi
}

_run_regen() {
  local -a command=("$REGEN_BIN" "$@")
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    "${command[@]}"
  else
    as_root "${command[@]}"
  fi
}

regen_user() {
  local target="${1:-}"
  local -a flags=()

  if [[ -z $target ]]; then
    log_err "regen_user requiere un usuario (ej. make regen-user USER=niri-test)."
    exit 2
  fi
  _require_regen_bin

  flags=(--admin-user "$INVOKING_USER")
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    flags+=(--dry-run)
  fi
  if [[ ${FORCE:-0} == "1" || ${FORCE:-false} == "true" ]]; then
    flags+=(--force)
  fi
  if [[ ${SKIP_BUILDS:-0} == "1" || ${SKIP_BUILDS:-false} == "true" ]]; then
    flags+=(--skip-builds)
  fi
  if [[ -n ${REPROVISION_CMD:-} ]]; then
    flags+=(--reprovision-cmd "$REPROVISION_CMD")
  fi
  if ((${#DISPOSABLE_USERS[@]} > 0)); then
    flags+=(--disposable-users "${DISPOSABLE_USERS[*]}")
  fi

  _run_regen "${flags[@]}" "$target"
}

regen_test_users() {
  local -a flags=()

  if ((${#DISPOSABLE_USERS[@]} == 0)); then
    log_ok "[✓] Sin cuentas descartables configuradas en workstation.yaml."
    return 0
  fi
  _require_regen_bin

  flags=(--batch --admin-user "$INVOKING_USER" --disposable-users "${DISPOSABLE_USERS[*]}")
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    flags+=(--dry-run)
  fi
  if [[ ${SKIP_BUILDS:-0} == "1" || ${SKIP_BUILDS:-false} == "true" ]]; then
    flags+=(--skip-builds)
  fi
  if [[ -n ${REPROVISION_CMD:-} ]]; then
    flags+=(--reprovision-cmd "$REPROVISION_CMD")
  fi

  _run_regen "${flags[@]}"
}
