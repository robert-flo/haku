#!/usr/bin/env bash
# Stage 1.30: idempotent auto-enable of systemd timers declared in synchub.yaml.
# Skips cleanly until $SYNCHUB_CONFIG_FILE exists and has real credentials for
# [$SYNCHUB_REMOTE_SECTION] (no placeholder tokens like TU_CLIENT_ID).

set -Eeuo pipefail

_synchub_has_real_config() {
  local cfg="${SYNCHUB_CONFIG_FILE:-}"
  local section="${SYNCHUB_REMOTE_SECTION:-gdrive}"

  [[ -n $cfg && -f $cfg && -r $cfg ]] || return 1
  grep -Fxq "[${section}]" "$cfg" || return 1
  if grep -Eq 'TU_CLIENT_ID|TU_CLIENT_SECRET|TU_CLAVE_DE_BOVEDA|"access_token":"\.\.\."' "$cfg"; then
    return 1
  fi
  return 0
}

_synchub_systemctl() {
  if [[ -n ${SYNCHUB_SYSTEMCTL_BIN:-} ]]; then
    "$SYNCHUB_SYSTEMCTL_BIN" "$@"
  else
    as_root systemctl "$@"
  fi
}

converge_synchub_timers() {
  local timer="" unit=""

  if ((${#SYNCHUB_TIMERS[@]} == 0)); then
    log_ok "[✓] sin timers declarados en synchub.timers."
    return 0
  fi

  if ! _synchub_has_real_config; then
    log_ok "[✓] synchub timers omitidos: ${SYNCHUB_CONFIG_FILE} ausente o con plantilla sin credenciales reales."
    return 0
  fi

  if [[ -z ${SYNCHUB_SYSTEMCTL_BIN:-} ]] && ! command -v systemctl > /dev/null 2>&1; then
    log_ok "[✓] systemctl no disponible; omitiendo activación de timers synchub."
    return 0
  fi

  for timer in "${SYNCHUB_TIMERS[@]}"; do
    [[ -n $timer ]] || continue
    unit="synchub@${timer}.timer"
    if _synchub_systemctl is-enabled --quiet "$unit" > /dev/null 2>&1; then
      log_ok "[✓] ya habilitado: ${unit}."
      continue
    fi
    log_change "[CAMBIO] Habilitando ${unit}..."
    CHANGES=$((CHANGES + 1))
    if [[ ${DRY_RUN:-false} == "true" ]]; then
      log_info "[DRY-RUN] Se ejecutaría: systemctl enable --now ${unit}"
      continue
    fi
    run _synchub_systemctl enable --now "$unit"
  done
}
