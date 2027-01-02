#!/usr/bin/env bash
# Stages 1.6–1.8 of onboarding: pre-refresh pacman hook installation,
# convergence of $PACMAN_CONF via that hook, and conditional pacman -Sy sync.

set -Eeuo pipefail

# Emits the executable pre-refresh hook script built from pacman-repo.yaml.
generate_pacman_hook_content() {
  local ignore_line="${PACMAN_IGNORE_PKGS[*]}"
  local anchors_line="${PACMAN_INCLUDE_ANCHORS[*]}"
  local first_ignore="${PACMAN_IGNORE_PKGS[0]:-}"

  cat << EOF
#!/usr/bin/env bash
set -Eeuo pipefail

PACMAN_CONF="\${PACMAN_CONF:-${PACMAN_CONF}}"
PACMAN_D="\${PACMAN_D:-${PACMAN_D}}"
REPO_NAME="${PACMAN_REPO_NAME}"
DEV_FLAG="\${DEV_FLAG:-\${PACMAN_D}/${PACMAN_DEV_FLAG_FILE}}"
DROPIN_PATH="\${DROPIN_PATH:-\${PACMAN_D}/${PACMAN_DROPIN_FILE}}"
IGNORE_LINE="${ignore_line}"
FIRST_IGNORE="${first_ignore}"
INCLUDE_ANCHORS="${anchors_line}"
EOF

  cat << 'EOF'

if [[ ! -f $PACMAN_CONF ]]; then
  echo "Error: no se encontró $PACMAN_CONF" >&2
  exit 1
fi

TMP_FILE="$(mktemp "${TMPDIR:-/tmp}/pacman.conf.XXXXXX")"
trap 'rm -f "$TMP_FILE"' EXIT

cp "$PACMAN_CONF" "$TMP_FILE"

# (1) Remove legacy inline [repo_name] / [omarchy-personal] sections and legacy Include lines.
for legacy_repo in "$REPO_NAME" "omarchy-personal"; do
  if grep -qE "^[[:space:]]*\\[${legacy_repo}\\]" "$TMP_FILE"; then
    awk -v repo="$legacy_repo" '
      BEGIN { skipping = 0 }
      $0 ~ "^[[:space:]]*\\[" repo "\\]" { skipping = 1; next }
      skipping && /^[[:space:]]*\[/ { skipping = 0 }
      skipping && /^[[:space:]]*$/ { skipping = 0; next }
      !skipping { print }
    ' "$TMP_FILE" > "${TMP_FILE}.migrated"
    mv "${TMP_FILE}.migrated" "$TMP_FILE"
  fi
done
if grep -qE "^[[:space:]]*Include[[:space:]]*=[[:space:]]*.*/omarchy-personal\.conf[[:space:]]*$" "$TMP_FILE"; then
  grep -vE "^[[:space:]]*Include[[:space:]]*=[[:space:]]*.*/omarchy-personal\.conf[[:space:]]*$" "$TMP_FILE" > "${TMP_FILE}.migrated" || true
  mv "${TMP_FILE}.migrated" "$TMP_FILE"
fi

# (2) Ensure Include = $DROPIN_PATH before the first matching anchor section.
INCLUDE_LINE="Include = ${DROPIN_PATH}"
if ! grep -qF "$INCLUDE_LINE" "$TMP_FILE"; then
  inserted_include=false
  for anchor in $INCLUDE_ANCHORS; do
    if grep -qE "^[[:space:]]*\\[${anchor}\\]" "$TMP_FILE"; then
      awk -v inc="$INCLUDE_LINE" -v anchor="$anchor" '
        !inserted && $0 ~ "^[[:space:]]*\\[" anchor "\\]" { print inc; inserted = 1 }
        { print }
      ' "$TMP_FILE" > "${TMP_FILE}.inc"
      mv "${TMP_FILE}.inc" "$TMP_FILE"
      inserted_include=true
      break
    fi
  done
  if [[ $inserted_include != "true" ]]; then
    printf '%s\n' "$INCLUDE_LINE" >> "$TMP_FILE"
  fi
fi

# (3) When the dev flag exists, ensure IgnorePkg follows [options].
if [[ -f $DEV_FLAG && -n $IGNORE_LINE ]]; then
  if [[ -z $FIRST_IGNORE ]] || ! grep -qE "^[[:space:]]*IgnorePkg.*${FIRST_IGNORE}" "$TMP_FILE"; then
    awk -v line="IgnorePkg = ${IGNORE_LINE}" '
      { print }
      !inserted && /^[[:space:]]*\[options\]/ {
        print line
        inserted = 1
      }
    ' "$TMP_FILE" > "${TMP_FILE}.ign"
    mv "${TMP_FILE}.ign" "$TMP_FILE"
  fi
fi

if ! cmp -s "$TMP_FILE" "$PACMAN_CONF"; then
  if [[ $EUID -ne 0 && ! -w $PACMAN_CONF ]]; then
    as_root install -m 644 "$TMP_FILE" "$PACMAN_CONF"
  else
    install -m 644 "$TMP_FILE" "$PACMAN_CONF"
  fi
fi
EOF
}

# Stage 1.6: installs the pre-refresh hook when missing or out of date.
ensure_pacman_hook() {
  local hook_file="${PACMAN_HOOK_DIR}/${PACMAN_HOOK_FILE}"
  local tmp_hook=""
  local user_group=""

  tmp_hook="$(mktemp "${TMPDIR:-/tmp}/${PACMAN_HOOK_FILE}.XXXXXX")"
  CLEANUP_FILES+=("$tmp_hook")
  generate_pacman_hook_content > "$tmp_hook"
  chmod +x "$tmp_hook"

  if [[ -f $hook_file ]] && cmp -s "$tmp_hook" "$hook_file"; then
    log_ok "[✓] ya el hook pre-refresh ${hook_file} está actualizado."
    return 0
  fi

  log_change "[CAMBIO] Instalando hook pre-refresh en ${hook_file}..."
  CHANGES=$((CHANGES + 1))

  if [[ $DRY_RUN == "true" ]]; then
    run install -m 0755 "$tmp_hook" "$hook_file"
    return 0
  fi

  mkdir -p -- "$PACMAN_HOOK_DIR"
  if is_root && [[ $INVOKING_USER != "root" ]]; then
    user_group="$(id -gn "$INVOKING_USER")"
    chown "${INVOKING_USER}:${user_group}" "$PACMAN_HOOK_DIR"
    install -m 0755 -o "$INVOKING_USER" -g "$user_group" "$tmp_hook" "$hook_file"
  else
    install -m 0755 "$tmp_hook" "$hook_file"
  fi
}

# Stage 1.7: converges $PACMAN_CONF by running the pre-refresh hook (or
# simulating it on temp files with diff -u in DRY_RUN).
converge_pacman_conf() {
  local hook_file="${PACMAN_HOOK_DIR}/${PACMAN_HOOK_FILE}"
  local tmp_pc="" tmp_pd="" tmp_hook="" tmp_before=""

  if [[ ! -f $PACMAN_CONF ]]; then
    log_err "No se encontró ${PACMAN_CONF}."
    exit 1
  fi

  log_info "Convergencia de ${PACMAN_CONF} mediante hook pre-refresh..."
  if [[ $DRY_RUN == "true" ]]; then
    tmp_pc="$(mktemp "${TMPDIR:-/tmp}/pacman.conf.dryrun.XXXXXX")"
    tmp_pd="$(mktemp -d "${TMPDIR:-/tmp}/pacman.d.dryrun.XXXXXX")"
    tmp_hook="$(mktemp "${TMPDIR:-/tmp}/hook.dryrun.XXXXXX")"
    CLEANUP_FILES+=("$tmp_pc" "$tmp_pd" "$tmp_hook")

    cp "$PACMAN_CONF" "$tmp_pc"
    render_pacman_dropin > "${tmp_pd}/${PACMAN_DROPIN_FILE}"
    if [[ $ROLE == "padre" ]]; then
      touch "${tmp_pd}/${PACMAN_DEV_FLAG_FILE}"
    fi

    generate_pacman_hook_content > "$tmp_hook"
    chmod +x "$tmp_hook"

    env \
      DROPIN_PATH="${PACMAN_D}/${PACMAN_DROPIN_FILE}" \
      DEV_FLAG="${tmp_pd}/${PACMAN_DEV_FLAG_FILE}" \
      PACMAN_CONF="$tmp_pc" \
      PACMAN_D="$tmp_pd" \
      bash "$tmp_hook"

    if ! cmp -s "$PACMAN_CONF" "$tmp_pc"; then
      log_change "[CAMBIO] pacman.conf se modificaría según el hook pre-refresh:"
      diff -u --label "$PACMAN_CONF" --label "$tmp_pc" "$PACMAN_CONF" "$tmp_pc" || true
      CHANGES=$((CHANGES + 1))
      PACMAN_CONFIG_CHANGED=true
    else
      log_ok "[✓] ya pacman.conf está convergido con el hook pre-refresh."
    fi
    return 0
  fi

  if [[ ! -f $hook_file ]]; then
    log_err "No se encontró el hook pre-refresh en ${hook_file}."
    exit 1
  fi

  tmp_before="$(mktemp "${TMPDIR:-/tmp}/pacman.conf.before.XXXXXX")"
  CLEANUP_FILES+=("$tmp_before")
  cp "$PACMAN_CONF" "$tmp_before"

  env \
    PACMAN_CONF="$PACMAN_CONF" \
    PACMAN_D="$PACMAN_D" \
    DROPIN_PATH="${PACMAN_D}/${PACMAN_DROPIN_FILE}" \
    DEV_FLAG="${PACMAN_D}/${PACMAN_DEV_FLAG_FILE}" \
    bash "$hook_file"

  if ! cmp -s "$tmp_before" "$PACMAN_CONF"; then
    log_change "[CAMBIO] pacman.conf convergido exitosamente por el hook pre-refresh."
    CHANGES=$((CHANGES + 1))
    PACMAN_CONFIG_CHANGED=true
  else
    log_ok "[✓] ya pacman.conf estaba convergido."
  fi
}

# Stage 1.8: synchronizes pacman databases only when config changed or the
# configured repository sync database is missing.
sync_pacman_db() {
  if [[ $PACMAN_CONFIG_CHANGED == "true" || ! -f $PACMAN_SYNC_DB ]]; then
    if [[ $DRY_RUN != "true" ]] && ! command -v pacman > /dev/null 2>&1; then
      log_err "No se encontró pacman en el PATH."
      exit 1
    fi
    log_change "[CAMBIO] Sincronizando base de datos [${PACMAN_REPO_NAME}] con pacman -Sy..."
    CHANGES=$((CHANGES + 1))
    run as_root pacman -Sy
  else
    log_ok "[✓] ya el repositorio ${PACMAN_REPO_NAME} y la base de datos de pacman están sincronizados."
  fi
}
