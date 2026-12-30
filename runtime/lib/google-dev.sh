#!/usr/bin/env bash
# Opt-in orchestrator for google-dev-setup (aur-google-dev duo).
# Reads parameters from dotfiles/.chezmoidata/google-dev.yaml. Runs --check
# first and applies only when [WARN] findings remain, keeping Run 2 at CHANGES=0.

set -Eeuo pipefail

require_google_dev() {
  if [[ -x $GOOGLE_DEV_BIN ]]; then
    return 0
  fi
  log_err "no se encontró google-dev-setup en '$GOOGLE_DEV_BIN' (instalalo en la etapa 00-duos)."
  exit 1
}

_google_dev_args() {
  local -n _out="$1"
  local components_csv=""
  _out=(
    --java "$GOOGLE_DEV_JAVA"
    --sdk-root "$GOOGLE_DEV_SDK_ROOT"
    --chrome-link "$GOOGLE_DEV_CHROME_LINK"
  )
  if ((${#GOOGLE_DEV_COMPONENTS[@]} > 0)); then
    local IFS=,
    components_csv="${GOOGLE_DEV_COMPONENTS[*]}"
    _out+=(--components "$components_csv")
  fi
}

converge_google_dev() {
  local -a args=()
  local check_out=""
  local status=0

  [[ ${GOOGLE_DEV_ENABLED:-false} == "true" ]] || return 0
  require_google_dev
  _google_dev_args args

  check_out="$("$GOOGLE_DEV_BIN" "${args[@]}" --check 2>&1)" || status=$?
  if ((status != 0)); then
    printf '%s\n' "$check_out" >&2
    log_err "google-dev-setup --check falló con exit $status."
    exit "$status"
  fi

  if ! grep -q '^\[WARN\]' <<< "$check_out"; then
    log_ok "[✓] Suite Google Dev ya está convergida."
    return 0
  fi

  CHANGES=$((CHANGES + 1))
  if [[ $DRY_RUN == "true" ]]; then
    log_change "Suite Google Dev tiene cambios pendientes (dry-run: no se aplican)."
    return 0
  fi

  log_change "Convergiendo Suite Google Dev vía google-dev-setup..."
  as_root "$GOOGLE_DEV_BIN" "${args[@]}"
}
