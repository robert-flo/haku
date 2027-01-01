#!/usr/bin/env bash
# Preflight of make install: the Omarchy update runs as the dedicated Omarchy
# user, never as the user who runs make install. The packages it installs are
# system-wide, while the desktop migrations it applies land only in the home
# of that Omarchy user, so the home of the caller stays untouched.
#
# When the caller already is the Omarchy user, the update runs directly.
# Otherwise it runs in a login context of that user, through the login
# command and flags from omarchy-preflight.yaml. Every value comes from
# omarchy-preflight.yaml or its environment override; a failure aborts.

set -Eeuo pipefail

# preflight_flag <name> <value> succeeds for true, fails for false, and
# aborts for anything else.
preflight_flag() {
  local name="$1"
  local value="$2"

  case "$value" in
    true) return 0 ;;
    false) return 1 ;;
    *)
      log_err "$name must be true or false, not $value."
      exit 1
      ;;
  esac
}

# require_preflight_user aborts when the configured Omarchy user does not
# exist on this machine.
require_preflight_user() {
  if ! getent passwd "$OMARCHY_PREFLIGHT_USER" > /dev/null; then
    log_err "The Omarchy preflight user $OMARCHY_PREFLIGHT_USER does not exist. Set omarchy_preflight.user or RF_OMARCHY_USER."
    exit 1
  fi
}

# run_preflight_update runs the update command and aborts with its exit
# status when it fails.
run_preflight_update() {
  local status=0

  "$@" || status=$?
  if ((status != 0)); then
    log_err "The Omarchy preflight failed with exit $status: $*"
    exit "$status"
  fi
}

# preflight_main runs the Omarchy update as the configured Omarchy user.
preflight_main() {
  local current_user=""
  local -a update_argv=() login_args=("${OMARCHY_PREFLIGHT_LOGIN_ARGS[@]}")

  if [[ -n ${RF_SKIP_PREFLIGHT:-} ]] && preflight_flag RF_SKIP_PREFLIGHT "$RF_SKIP_PREFLIGHT"; then
    log_info "Omarchy preflight skipped by RF_SKIP_PREFLIGHT."
    return 0
  fi
  if ! preflight_flag omarchy_preflight.enabled "$OMARCHY_PREFLIGHT_ENABLED"; then
    log_info "Omarchy preflight is disabled in the runtime settings."
    return 0
  fi

  require_preflight_user
  read -r -a update_argv <<< "$OMARCHY_PREFLIGHT_UPDATE_COMMAND"

  if [[ ${PREFLIGHT_DRY_RUN:-0} == 1 || ${PREFLIGHT_DRY_RUN:-0} == true ]]; then
    log_change "Omarchy preflight would run $OMARCHY_PREFLIGHT_UPDATE_COMMAND as $OMARCHY_PREFLIGHT_USER (dry-run: not executed)."
    return 0
  fi

  current_user="$(id -un)"
  if [[ $current_user == "$OMARCHY_PREFLIGHT_USER" ]]; then
    log_change "Running $OMARCHY_PREFLIGHT_UPDATE_COMMAND as $current_user..."
    run_preflight_update "${update_argv[@]}"
  else
    log_change "Running $OMARCHY_PREFLIGHT_UPDATE_COMMAND as $OMARCHY_PREFLIGHT_USER..."
    if [[ ${HAKU_NON_INTERACTIVE:-0} == "1" && ${OMARCHY_PREFLIGHT_LOGIN_BIN##*/} == "sudo" ]]; then
      login_args=(-n "${login_args[@]}")
    fi
    run_preflight_update "$OMARCHY_PREFLIGHT_LOGIN_BIN" \
      "${login_args[@]}" "$OMARCHY_PREFLIGHT_USER" "${update_argv[@]}"
  fi
  log_ok "[✓] Omarchy preflight finished as $OMARCHY_PREFLIGHT_USER."
}
