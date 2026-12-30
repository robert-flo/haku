#!/usr/bin/env bash
# Surgical Layer 01 orchestrators for workstation-converge (0.2.0-5+):
#   - hardware (--hardware-only): Intel i915 + OCR global
#   - amnesic  (--amnesic-only):  disposable users PAM/UFW/polkit
#   - sddm     (--sddm-only):     SDDM Rice theme without autologin
# haku only orchestrates them with switches from workstation.yaml.

set -Eeuo pipefail

# Runs workstation-converge with the given surgical flag. Dry runs stay
# unprivileged; real applies elevate via as_root.
_run_layer01_duo() {
  local mode_flag="$1"
  shift
  local -a command=("$WORKSTATION_CONVERGE_BIN" "$mode_flag" --non-interactive "$@")

  if [[ $DRY_RUN == "true" ]]; then
    "${command[@]}"
  else
    as_root "${command[@]}"
  fi
}

# _converge_layer01_mode <label> <mode_flag> [extra duo args...]
# Runs --check first without writing: exit 0 means converged (CHANGES stays);
# exit 1 means drift (CHANGES increments and apply runs unless DRY_RUN=true).
_converge_layer01_mode() {
  local label="$1"
  local mode_flag="$2"
  shift 2
  local status=0

  require_workstation_converge
  _run_layer01_duo "$mode_flag" "$@" --check || status=$?
  if ((status == 0)); then
    log_ok "[✓] $label ya está convergido."
    return 0
  fi
  if ((status != 1)); then
    log_err "workstation-converge $mode_flag --check falló con exit $status."
    exit "$status"
  fi

  CHANGES=$((CHANGES + 1))
  if [[ $DRY_RUN == "true" ]]; then
    log_change "$label tiene cambios pendientes (dry-run: no se aplican)."
    return 0
  fi
  log_change "Convergiendo $label vía workstation-converge $mode_flag..."
  _run_layer01_duo "$mode_flag" "$@"
}

converge_hardware() {
  if [[ ${WORKSTATION_HARDWARE_ENABLED:-false} != "true" ]]; then
    log_ok "[✓] Hardware desactivado en workstation.yaml (hardware: false)."
    return 0
  fi
  _converge_layer01_mode "Hardware (Intel i915/OCR)" "--hardware-only" \
    --admin-user "$INVOKING_USER"
}

converge_amnesic() {
  if [[ ${WORKSTATION_AMNESIC_ENABLED:-false} != "true" ]]; then
    log_ok "[✓] Usuarios amnésicos desactivados en workstation.yaml (amnesic: false)."
    return 0
  fi
  if ((${#DISPOSABLE_USERS[@]} == 0)); then
    log_ok "[✓] Sin usuarios descartables configurados en workstation.yaml."
    return 0
  fi
  _converge_layer01_mode "Usuarios amnésicos" "--amnesic-only" \
    --admin-user "$INVOKING_USER" \
    --disposable-users "${DISPOSABLE_USERS[*]}"
}

converge_sddm() {
  local -a extra=()
  if [[ ${WORKSTATION_SDDM_ENABLED:-false} != "true" ]]; then
    log_ok "[✓] SDDM desactivado en workstation.yaml (sddm: false)."
    return 0
  fi
  if [[ -n ${HAKU_SDDM_WALLPAPER:-} ]]; then
    extra+=(--sddm-wallpaper "$HAKU_SDDM_WALLPAPER")
  fi
  _converge_layer01_mode "SDDM (tema Rice)" "--sddm-only" \
    --admin-user "$INVOKING_USER" "${extra[@]}"
}
