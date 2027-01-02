#!/usr/bin/env bash
# Stages 1.4 and 1.5 of onboarding: pacman drop-in for the haku-arch
# repository and role-dependent development flag under $PACMAN_D. Both steps
# set PACMAN_CONFIG_CHANGED=true only when they actually change state.

set -Eeuo pipefail

# Renders the pacman repository drop-in content from pacman-repo.yaml.
render_pacman_dropin() {
  local server=""

  if ((${#PACMAN_REPO_SERVERS[@]} == 0)); then
    log_err "pacman_repo.servers está vacío en pacman-repo.yaml."
    exit 1
  fi

  printf '[%s]\n' "$PACMAN_REPO_NAME"
  printf 'SigLevel = %s\n' "$PACMAN_REPO_SIG_LEVEL"
  for server in "${PACMAN_REPO_SERVERS[@]}"; do
    printf 'Server = %s\n' "$server"
  done
}

# Stage 1.4: installs or updates $PACMAN_D/$PACMAN_DROPIN_FILE only when missing
# or its content differs from the rendered drop-in.
ensure_pacman_dropin() {
  local dropin_target="${PACMAN_D}/${PACMAN_DROPIN_FILE}"
  local tmp_dropin=""

  tmp_dropin="$(mktemp "${TMPDIR:-/tmp}/${PACMAN_DROPIN_FILE}.XXXXXX")"
  CLEANUP_FILES+=("$tmp_dropin")
  render_pacman_dropin > "$tmp_dropin"

  local legacy_dropin="${PACMAN_D}/omarchy-personal.conf"
  if [[ $legacy_dropin != "$dropin_target" && -f $legacy_dropin ]]; then
    log_change "[CAMBIO] Retirando drop-in heredado ${legacy_dropin}..."
    CHANGES=$((CHANGES + 1))
    PACMAN_CONFIG_CHANGED=true
    run as_root_for_path "$PACMAN_D" rm -f -- "$legacy_dropin"
  fi

  if [[ -f $dropin_target ]] && cmp -s "$tmp_dropin" "$dropin_target"; then
    log_ok "[✓] ya el drop-in ${dropin_target} está actualizado."
    return 0
  fi

  log_change "[CAMBIO] Instalando drop-in de pacman en ${dropin_target}..."
  CHANGES=$((CHANGES + 1))
  PACMAN_CONFIG_CHANGED=true
  if [[ $DRY_RUN == "true" ]]; then
    run install -m 644 "$tmp_dropin" "$dropin_target"
  else
    as_root_for_path "$PACMAN_D" mkdir -p -- "$PACMAN_D"
    as_root_for_path "$PACMAN_D" install -m 644 "$tmp_dropin" "$dropin_target"
  fi
}

# Stage 1.5: ensures $PACMAN_D/$PACMAN_DEV_FLAG_FILE exists for ROLE=padre and
# is absent for ROLE=hija.
ensure_pacman_dev_flag() {
  local dev_flag="${PACMAN_D}/${PACMAN_DEV_FLAG_FILE}"
  local legacy_flag="${PACMAN_D}/omarchy-personal-dev.flag"

  if [[ $legacy_flag != "$dev_flag" && -f $legacy_flag ]]; then
    log_change "[CAMBIO] Retirando flag heredado ${legacy_flag}..."
    CHANGES=$((CHANGES + 1))
    PACMAN_CONFIG_CHANGED=true
    run as_root_for_path "$PACMAN_D" rm -f -- "$legacy_flag"
  fi

  case "$ROLE" in
    padre)
      if [[ -f $dev_flag ]]; then
        log_ok "[✓] ya el flag de desarrollo ${dev_flag} está presente."
        return 0
      fi
      log_change "[CAMBIO] Creando flag de desarrollo ${dev_flag}..."
      CHANGES=$((CHANGES + 1))
      PACMAN_CONFIG_CHANGED=true
      if [[ $DRY_RUN == "true" ]]; then
        run touch "$dev_flag"
      else
        as_root_for_path "$PACMAN_D" mkdir -p -- "$PACMAN_D"
        as_root_for_path "$PACMAN_D" touch "$dev_flag"
      fi
      ;;
    hija)
      if [[ -f $dev_flag ]]; then
        log_change "[CAMBIO] Eliminando flag de desarrollo ${dev_flag} (Modo HIJA)..."
        CHANGES=$((CHANGES + 1))
        # shellcheck disable=SC2034 # shared run state read by subsequent stages
        PACMAN_CONFIG_CHANGED=true
        run as_root_for_path "$PACMAN_D" rm -f -- "$dev_flag"
      else
        log_ok "[✓] ya el flag de desarrollo ${dev_flag} no está presente."
      fi
      ;;
    *)
      log_err "Rol inválido o vacío para el flag de desarrollo: '${ROLE}' (esperado: padre o hija)."
      exit 1
      ;;
  esac
}
