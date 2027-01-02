#!/usr/bin/env bash
# Resolves declarative user context from profiles.yaml for haku session-sync.

set -Eeuo pipefail

# Detects whether the target user currently has a live user systemd manager.
ss_detect_user_systemd() {
  local systemctl_bin="${HAKU_SESSION_SYNC_SYSTEMCTL:-systemctl}"
  command -v "$systemctl_bin" > /dev/null 2>&1 || return 1
  "$systemctl_bin" --user show-environment > /dev/null 2>&1
}

# Detects whether a graphical session (Wayland/X11) is active in the environment
# or via loginctl for the resolved user.
ss_detect_graphical_session() {
  local user="$1"
  local uid="" runtime="" session="" stype=""

  if [[ -n ${WAYLAND_DISPLAY:-}${DISPLAY:-} ]]; then
    return 0
  fi

  uid="$(id -u "$user" 2> /dev/null || true)"
  [[ -n $uid ]] || return 1
  runtime="/run/user/$uid"
  [[ -S "$runtime/bus" ]] || return 1

  command -v loginctl > /dev/null 2>&1 || return 1
  session="$(loginctl show-user "$user" --property=Display --value 2> /dev/null || true)"
  [[ -n $session ]] || return 1
  stype="$(loginctl show-session "$session" --property=Type --value 2> /dev/null || true)"
  [[ $stype == "wayland" || $stype == "x11" ]] || return 1
  [[ $(loginctl show-session "$session" --property=Active --value 2> /dev/null || true) == "yes" ]]
}

# Populates SS_* variables and active packs array SS_ACTIVE_PACKS for $target_user.
# Returns:
#   0 when user is resolved (declared or via HAKU_SESSION_SYNC_PROFILE_JSON)
#   3 when user is undeclared in profiles.yaml
ss_resolve_context() {
  local target_user="$1"
  local explicit_home="${2:-}"
  local profile_json="" account="" passwd_home="" current_user=""

  current_user="${USER:-$(id -un)}"

  if [[ -n ${HAKU_SESSION_SYNC_PROFILE_JSON:-} ]]; then
    profile_json="$HAKU_SESSION_SYNC_PROFILE_JSON"
  else
    if ! packs_user_declared "$target_user"; then
      return 3
    fi
    profile_json="$(packs_resolve_json "$target_user")"
  fi

  SS_USER="$(jq -r '.user.name' <<< "$profile_json")"
  if [[ -n $explicit_home ]]; then
    SS_HOME="$explicit_home"
  elif [[ $target_user == "$current_user" && -n ${HOME:-} ]]; then
    SS_HOME="$HOME"
  elif account="$(getent -s files passwd "$target_user" 2> /dev/null || getent passwd "$target_user" 2> /dev/null)"; then
    IFS=: read -r _ _ _ _ _ passwd_home _ <<< "$account"
    SS_HOME="${passwd_home:-/home/$target_user}"
  else
    SS_HOME="/home/$target_user"
  fi

  SS_SHELL_ID="$(jq -r '.shell_id // ""' <<< "$profile_json")"
  SS_SHELL_TYPE="$(jq -r '.shell.type // ""' <<< "$profile_json")"
  SS_DISPOSABLE="$(jq -r 'if .user.disposable == true then "true" else "false" end' <<< "$profile_json")"
  SS_PERSONAL_AGENTS="$(jq -r 'if .user.personal_agents == true then "true" else "false" end' <<< "$profile_json")"
  SS_HAS_OWNER_PACK="$(jq -r 'if ((.packs // []) | index("40-owner")) != null then "true" else "false" end' <<< "$profile_json")"

  # shellcheck disable=SC2034 # consumed by session-sync/lib/engine.sh
  mapfile -t SS_ACTIVE_PACKS < <(jq -r '.packs[]? // empty' <<< "$profile_json")

  if [[ -n ${HAKU_SESSION_SYNC_STATE_DIR:-} ]]; then
    SS_STATE_DIR="$HAKU_SESSION_SYNC_STATE_DIR"
  elif [[ -n $explicit_home || $target_user != "$current_user" ]]; then
    SS_STATE_DIR="$SS_HOME/.local/state/haku/session-sync"
  else
    SS_STATE_DIR="${XDG_STATE_HOME:-$SS_HOME/.local/state}/haku/session-sync"
  fi

  if [[ -n ${HAKU_SESSION_SYNC_USER_SYSTEMD:-} ]]; then
    SS_HAS_USER_SYSTEMD="$HAKU_SESSION_SYNC_USER_SYSTEMD"
  elif ss_detect_user_systemd; then
    SS_HAS_USER_SYSTEMD="true"
  else
    SS_HAS_USER_SYSTEMD="false"
  fi

  if [[ -n ${HAKU_SESSION_SYNC_GRAPHICAL:-} ]]; then
    SS_HAS_GRAPHICAL_SESSION="$HAKU_SESSION_SYNC_GRAPHICAL"
  elif ss_detect_graphical_session "$SS_USER"; then
    SS_HAS_GRAPHICAL_SESSION="true"
  else
    SS_HAS_GRAPHICAL_SESSION="false"
  fi

  export SS_USER SS_HOME SS_SHELL_ID SS_SHELL_TYPE SS_DISPOSABLE
  export SS_PERSONAL_AGENTS SS_HAS_OWNER_PACK SS_STATE_DIR
  export SS_HAS_USER_SYSTEMD SS_HAS_GRAPHICAL_SESSION
}
