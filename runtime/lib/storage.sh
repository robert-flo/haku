#!/usr/bin/env bash
# Stages 1.1 and 1.2 of onboarding: base system packages (acl, git) and
# convergence of the shared root directory ($ZROOT) via the installed
# shared_dir duo. haku inspects state first and only delegates mutations
# when drift is detected.

set -Eeuo pipefail

# Validates that storage.yaml values match what aur-shared_dir enforces.
validate_storage_contract() {
  if [[ $STORAGE_GROUP != "wheel" ]]; then
    log_err "storage.group='$STORAGE_GROUP' no es compatible con aur-shared_dir (fija group=wheel)."
    exit 1
  fi

  if [[ $STORAGE_MODE != "2770" ]]; then
    log_err "storage.mode='$STORAGE_MODE' no es compatible con aur-shared_dir (fija mode=2770)."
    exit 1
  fi
}

# Ensures required tools (pacman, shared_dir) are installed before mutating.
require_storage_pacman() {
  if ! command -v pacman > /dev/null 2>&1; then
    log_err "No se encontró pacman en el PATH."
    exit 1
  fi
}

require_storage_bin() {
  if ! bootstrap_bin_available "$STORAGE_BIN"; then
    log_err "No se encontró shared_dir en ${STORAGE_BIN}. Instalá el paquete shared_dir (etapa 00-duos)."
    exit 1
  fi
}

# Returns 0 when the directory exposes the required group and default ACLs.
shared_dir_has_required_acls() {
  local target="$1"
  local acls=""

  acls="$(getfacl -p "$target" 2> /dev/null)" || return 1
  grep -qx "group:${STORAGE_GROUP}:rwx" <<< "$acls" &&
    grep -qx "default:group:${STORAGE_GROUP}:rwx" <<< "$acls"
}

# Populates the caller's array with the shared_dir invocation arguments.
build_shared_dir_args() {
  local -n out_args="$1"
  local target="$2"

  # shellcheck disable=SC2034 # nameref updated for caller
  out_args=()
  if [[ $STORAGE_MONITORING != "true" ]]; then
    out_args+=(--no-monitoring)
  fi
  out_args+=(--owner "$STORAGE_OWNER" "$target")
}

# Stage 1.1: ensures base packages declared in storage.yaml are installed.
ensure_base_packages() {
  if ((${#STORAGE_BASE_PACKAGES[@]} == 0)); then
    log_ok "[✓] no hay paquetes base configurados en storage.base_packages."
    return 0
  fi

  require_storage_pacman

  if pacman -Q "${STORAGE_BASE_PACKAGES[@]}" > /dev/null 2>&1; then
    log_ok "[✓] ya los paquetes base ${STORAGE_BASE_PACKAGES[*]} están instalados."
    return 0
  fi

  log_change "[CAMBIO] Instalando paquetes requeridos: ${STORAGE_BASE_PACKAGES[*]}..."
  CHANGES=$((CHANGES + 1))
  run as_root pacman -S --needed --noconfirm "${STORAGE_BASE_PACKAGES[@]}"
}

# Stage 1.2: verifies owner, mode, and ACLs of $ZROOT independently and
# delegates convergence to the shared_dir duo only when missing or drifted.
ensure_zroot_storage() {
  local expected_owner="${STORAGE_OWNER}:${STORAGE_GROUP}"
  local current_owner="" current_mode=""
  local needs_converge=false
  local -a shared_dir_args=()

  validate_storage_contract

  if [[ ! -d $ZROOT ]]; then
    log_change "[CAMBIO] Creando directorio raíz compartido $ZROOT..."
    CHANGES=$((CHANGES + 1))
    needs_converge=true
  else
    current_owner="$(stat -c '%U:%G' "$ZROOT" 2> /dev/null || true)"
    if [[ $current_owner != "$expected_owner" ]]; then
      log_change "[CAMBIO] Asignando propietario ${expected_owner} a $ZROOT (actual: ${current_owner})..."
      CHANGES=$((CHANGES + 1))
      needs_converge=true
    else
      log_ok "[✓] ya el propietario de $ZROOT es ${expected_owner}."
    fi

    current_mode="$(stat -c '%a' "$ZROOT" 2> /dev/null || true)"
    if [[ $current_mode == "$STORAGE_MODE" ]]; then
      log_ok "[✓] ya los permisos de $ZROOT son válidos (${current_mode})."
    else
      log_change "[CAMBIO] Ajustando permisos de $ZROOT a ${STORAGE_MODE} (actual: ${current_mode})..."
      CHANGES=$((CHANGES + 1))
      needs_converge=true
    fi

    if shared_dir_has_required_acls "$ZROOT"; then
      log_ok "[✓] ya las ACLs de $ZROOT están configuradas correctamente."
    else
      log_change "[CAMBIO] Configurando ACLs requeridas (group:${STORAGE_GROUP}:rwx y default) en $ZROOT..."
      CHANGES=$((CHANGES + 1))
      needs_converge=true
    fi
  fi

  if [[ $needs_converge != "true" ]]; then
    return 0
  fi

  if [[ $DRY_RUN == "true" ]]; then
    build_shared_dir_args shared_dir_args "$ZROOT"
    log_info "[DRY-RUN] Se ejecutaría: $STORAGE_BIN ${shared_dir_args[*]}"
    return 0
  fi

  require_storage_bin
  build_shared_dir_args shared_dir_args "$ZROOT"
  run "$STORAGE_BIN" "${shared_dir_args[@]}"
}
