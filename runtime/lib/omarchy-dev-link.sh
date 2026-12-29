#!/usr/bin/env bash
# Stage 2 PADRE (d) of onboarding: Live Mode activation via `omarchy dev link`.
# Runs strictly as OMARCHY_PREFLIGHT_USER (never as niri or bare root), and
# compares $OMARCHY_CONF against realpath($DEV_DIR) so symlinks like
# /z/fo-omarchy match accurately on subsequent runs.

set -Eeuo pipefail

# Runs an Omarchy CLI command as OMARCHY_PREFLIGHT_USER (directly when the
# caller already is that user, otherwise through the configured login wrapper).
run_as_omarchy_user() {
  local current_user=""

  current_user="$(id -un)"
  if [[ $current_user == "$OMARCHY_PREFLIGHT_USER" ]]; then
    "$@"
  else
    "$OMARCHY_PREFLIGHT_LOGIN_BIN" \
      "${OMARCHY_PREFLIGHT_LOGIN_ARGS[@]}" "$OMARCHY_PREFLIGHT_USER" "$@"
  fi
}

# Stage 2.9: ensures $OMARCHY_CONF points OMARCHY_PATH at realpath($DEV_DIR).
ensure_omarchy_dev_link() {
  local dev_dir_real=""
  local expected_line=""
  local omarchy_conf_content=""

  if [[ $DRY_RUN != "true" ]] && [[ ! -e $DEV_DIR ]]; then
    log_err "DEV_DIR '${DEV_DIR}' no existe; no se puede activar Modo Live."
    exit 1
  fi

  dev_dir_real="$(realpath -e "$DEV_DIR" 2> /dev/null || printf '%s\n' "$DEV_DIR")"
  expected_line="export OMARCHY_PATH=\"${dev_dir_real}\""
  log_info "Verificando Modo Live hacia ${dev_dir_real}..."

  if ! command -v omarchy > /dev/null 2>&1; then
    if [[ $DRY_RUN == "true" ]]; then
      log_change "[CAMBIO] Activando Modo Live apuntando a ${dev_dir_real}..."
      CHANGES=$((CHANGES + 1))
      run run_as_omarchy_user omarchy dev link "$dev_dir_real" --no-reboot
      return 0
    fi
    log_err "Comando 'omarchy' no encontrado en PATH. En modo PADRE 'omarchy dev link' es obligatorio."
    exit 1
  fi

  if [[ -f $OMARCHY_CONF ]]; then
    omarchy_conf_content="$(< "$OMARCHY_CONF")"
    if grep -qxF -- "$expected_line" <<< "$omarchy_conf_content"; then
      log_ok "[✓] ya Modo Live de desarrollo apunta a ${dev_dir_real} (ruta real)."
      return 0
    fi
  fi

  log_change "[CAMBIO] Activando Modo Live apuntando a ${dev_dir_real}..."
  CHANGES=$((CHANGES + 1))
  if [[ $DRY_RUN == "true" ]]; then
    run run_as_omarchy_user omarchy dev link "$dev_dir_real" --no-reboot
    return 0
  fi

  require_preflight_user
  run_as_omarchy_user omarchy dev link "$dev_dir_real" --no-reboot
  log_ok "[✓] ya Modo Live configurado exitosamente hacia ${dev_dir_real}."
  log_info "Abrí una terminal nueva (o 'source ~/.bashrc') para tomar el nuevo OMARCHY_PATH."
}
