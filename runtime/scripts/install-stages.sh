#!/usr/bin/env bash
# shellcheck disable=SC2030,SC2031 # stage runner intentionally isolates each stage in a subshell
# Deterministic Plane 1 system stage orchestrator (replaces imperative
# dotfiles/.chezmoiscripts wrappers so chezmoi remains 100% pure declarative).
# Scheduled to be collapsed into `workstation-converge --profiles` in Ola 3.

set -Eeuo pipefail

_run_plane1_stage() {
  local role="$1"
  local script_name="$2"
  local fn_name="$3"

  (
    # shellcheck disable=SC2034 # read by stage main functions
    ROLE="$role"
    export HAKU_ROLE="$role"
    export DRY_RUN=false
    if [[ -n $script_name ]]; then
      local script_path="$HAKU_RUNTIME_DIR/scripts/$script_name"
      if [[ ! -f $script_path ]]; then
        log_err "Falta etapa de instalación: $script_path"
        exit 1
      fi
      # shellcheck disable=SC1090
      source "$script_path"
    fi
    "$fn_name"
  )
}

install_system_stages() {
  local role="${HAKU_ROLE:-${DEFAULT_ROLE:-padre}}"
  local -a stages=(
    "network-and-repos.sh:network_and_repos_main"
    "duos.sh:duos_main"
    "users.sh:users_main"
    "sudoers.sh:sudoers_main"
    "bootstrap.sh:bootstrap_main"
    "forkhub.sh:forkhub_main"
    "storage.sh:storage_main"
    "keyring.sh:keyring_main"
    "pacman-repo.sh:pacman_repo_main"
    "pacman-hook.sh:pacman_hook_main"
    "hardware.sh:hardware_main"
    "amnesic.sh:amnesic_main"
    "sddm.sh:sddm_main"
    "packages.sh:packages_main"
    "workspace.sh:workspace_main"
    "workspace-perms.sh:workspace_perms_main"
    "workspace-links.sh:workspace_links_main"
    "omarchy-dev-link.sh:omarchy_dev_link_main"
    "omarchy-hija.sh:omarchy_hija_main"
    "google-dev.sh:google_dev_main"
    "ssh-sync.sh:ssh_sync_main"
    "synchub-timers.sh:synchub_timers_main"
    "system-extras.sh:system_extras_main"
    "stack.sh:stack_main"
    ":converge_all_layers"
    "verify.sh:verify_main"
  )

  if [[ ${DRY_RUN:-false} == "true" ]]; then
    log_info "[DRY-RUN] Plane 1 stages (${role}): ${#stages[@]} etapas verificadas"
    local pair="" sname=""
    for pair in "${stages[@]}"; do
      sname="${pair%%:*}"
      if [[ -n $sname && ! -f "$HAKU_RUNTIME_DIR/scripts/$sname" ]]; then
        log_err "Falta etapa de instalación: $HAKU_RUNTIME_DIR/scripts/$sname"
        return 1
      fi
    done
    return 0
  fi

  local pair="" sname="" fname=""
  for pair in "${stages[@]}"; do
    sname="${pair%%:*}"
    fname="${pair#*:}"
    _run_plane1_stage "$role" "$sname" "$fname"
  done
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  _caller_dry_run="${DRY_RUN:-false}"
  HAKU_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
  # shellcheck source=runtime/lib/load.sh
  # shellcheck disable=SC1091
  source "$HAKU_ROOT/runtime/lib/load.sh"
  case "$_caller_dry_run" in
    1 | true) DRY_RUN=true ;;
    *) DRY_RUN=false ;;
  esac
  install_system_stages "$@"
fi
