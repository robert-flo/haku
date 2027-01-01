#!/usr/bin/env bash
# Declarative orchestrators for workstation-converge layers 02-07 (C7-C12).
# Each layer is opt-in via dotfiles/.chezmoidata/converge.yaml and uses
# --check before applying via as_root.

set -Eeuo pipefail

_run_layer_duo() {
  local layer_id="$1"
  shift
  local -a command=("$WORKSTATION_CONVERGE_BIN" --layer "$layer_id" --non-interactive "$@")

  if [[ $DRY_RUN == "true" ]]; then
    "${command[@]}"
  else
    as_root "${command[@]}"
  fi
}

_converge_layer() {
  local label="$1"
  local layer_id="$2"
  shift 2
  local status=0

  require_workstation_converge
  _run_layer_duo "$layer_id" "$@" --check || status=$?
  if ((status == 0)); then
    log_ok "[✓] $label ya está convergido."
    return 0
  fi
  if ((status != 1)); then
    log_err "workstation-converge --layer $layer_id --check falló con exit $status."
    exit "$status"
  fi

  CHANGES=$((CHANGES + 1))
  if [[ $DRY_RUN == "true" ]]; then
    log_change "$label tiene cambios pendientes (dry-run: no se aplican)."
    return 0
  fi
  log_change "Convergiendo $label vía workstation-converge --layer $layer_id..."
  _run_layer_duo "$layer_id" "$@"
}

converge_layer_02() {
  [[ ${CONVERGE_LAYER_02:-false} == "true" ]] || return 0
  _converge_layer "Capa 02 (wallpapers)" "02" --admin-user "$INVOKING_USER" \
    --wallpapers-dir "$CONVERGE_WALLPAPERS_DIR" --wallpapers-repo "$CONVERGE_WALLPAPERS_REPO"
}

converge_layer_03() {
  [[ ${CONVERGE_LAYER_03:-false} == "true" ]] || return 0
  _converge_layer "Capa 03 (paquetes/toolchain)" "03" --admin-user "$INVOKING_USER"
}

converge_layer_04() {
  [[ ${CONVERGE_LAYER_04:-false} == "true" ]] || return 0
  # An unscoped layer 04 always runs the alexsh installer, even if disabled.
  _converge_layer "Capa 04 (escritorios)" "04" --admin-user "$INVOKING_USER" --only-user niri
}

converge_layer_05() {
  local -a extra=()
  [[ ${CONVERGE_LAYER_05:-false} == "true" ]] || return 0
  extra+=(--nvims-dir "$CONVERGE_NVIMS_DIR")
  if ((${#CONVERGE_NVIMS_REPOS[@]} > 0)); then
    extra+=(--nvims-repos "${CONVERGE_NVIMS_REPOS[*]}")
  fi
  _converge_layer "Capa 05 (Neovim dual)" "05" --admin-user "$INVOKING_USER" "${extra[@]}"
}

converge_layer_07() {
  local unit=""
  local -a extra=() timers=()
  [[ ${CONVERGE_LAYER_07:-false} == "true" ]] || return 0
  for unit in "${CONVERGE_TIMERS[@]}"; do
    if [[ $unit == "sandbox-btrfs-boot-reset.service" ]] &&
      ! jq -e '.profiles.users.sandbox.enabled == true' <<< "$HAKU_CONFIG" > /dev/null; then
      continue
    fi
    timers+=("$unit")
  done
  if ((${#timers[@]} > 0)); then
    extra+=(--timers "${timers[*]}")
  fi
  if ((${#CONVERGE_OBSOLETE_FORKHUB_CONFS[@]} > 0)); then
    extra+=(--obsolete-forkhub-confs "${CONVERGE_OBSOLETE_FORKHUB_CONFS[*]}")
  fi
  _converge_layer "Capa 07 (timers/forkhub)" "07" --admin-user "$INVOKING_USER" "${extra[@]}"
}

converge_all_layers() {
  converge_layer_02
  converge_layer_03
  converge_layer_04
  converge_layer_05
  converge_layer_07
}
