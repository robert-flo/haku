#!/usr/bin/env bash
# CLI entrypoint for haku session-sync.
# Synchronizes imperative user/graphical session state outside chezmoi.

set -Eeuo pipefail

session_sync_usage() {
  cat << 'EOF'
haku session-sync — Sincronizador modular e idempotente de sesión de usuario

Uso:
  haku session-sync [OPCIONES]

Opciones:
  --only <selector>   Ejecuta solo el pack o módulo indicado (repetible o separado por comas).
                      Ejemplos: --only 20-agents, --only bat-theme-cache, --only 40-owner/kaku-board-database
  --check             Verifica convergencia sin mutar archivos ni servicios (exit 0 si convergente, 1 si hay drift)
  -n, --dry-run       Muestra qué cambios aplicaría sin mutar el sistema
  --list              Lista los módulos activos resueltos desde profiles.yaml para el usuario
  --user <usuario>    Usuario declarado en profiles.yaml (default: usuario actual)
  --home <directorio> Sobrescribe el directorio HOME objetivo (útil en sandboxes y pruebas)
  -h, --help          Muestra esta ayuda
EOF
}

session_sync_main() {
  local mode="sync"
  local list_only=false
  local target_user="${HAKU_SESSION_SYNC_USER:-${USER:-$(id -un)}}"
  local target_home="${HAKU_SESSION_SYNC_HOME:-}"
  local -a selectors=()
  local raw_sel="" item=""

  while (($# > 0)); do
    case "$1" in
      --only)
        if (($# < 2)) || [[ -z ${2:-} || ${2:-} == -* ]]; then
          log_err "La opción --only requiere un pack o módulo (ej. --only 20-agents)."
          return 2
        fi
        raw_sel="$2"
        IFS=',' read -r -a _parts <<< "$raw_sel"
        for item in "${_parts[@]}"; do
          [[ -n $item ]] && selectors+=("$item")
        done
        shift 2
        ;;
      --only=*)
        raw_sel="${1#--only=}"
        if [[ -z $raw_sel ]]; then
          log_err "La opción --only requiere un valor no vacío."
          return 2
        fi
        IFS=',' read -r -a _parts <<< "$raw_sel"
        for item in "${_parts[@]}"; do
          [[ -n $item ]] && selectors+=("$item")
        done
        shift
        ;;
      --check)
        mode="check"
        shift
        ;;
      -n | --dry-run)
        mode="dry-run"
        shift
        ;;
      --list)
        list_only=true
        shift
        ;;
      --user)
        if (($# < 2)) || [[ -z ${2:-} || ${2:-} == -* ]]; then
          log_err "La opción --user requiere un nombre de usuario."
          return 2
        fi
        target_user="$2"
        shift 2
        ;;
      --user=*)
        target_user="${1#--user=}"
        if [[ -z $target_user ]]; then
          log_err "La opción --user requiere un nombre de usuario."
          return 2
        fi
        shift
        ;;
      --home)
        if (($# < 2)) || [[ -z ${2:-} || ${2:-} == -* ]]; then
          log_err "La opción --home requiere una ruta de directorio."
          return 2
        fi
        target_home="$2"
        shift 2
        ;;
      --home=*)
        target_home="${1#--home=}"
        if [[ -z $target_home ]]; then
          log_err "La opción --home requiere una ruta de directorio."
          return 2
        fi
        shift
        ;;
      -h | --help)
        session_sync_usage
        return 0
        ;;
      *)
        log_err "Opción desconocida para session-sync: $1"
        session_sync_usage >&2
        return 2
        ;;
    esac
  done

  if [[ ${DRY_RUN:-false} == "true" && $mode == "sync" ]]; then
    mode="dry-run"
  fi

  local ctx_rc=0
  ss_resolve_context "$target_user" "$target_home" || ctx_rc=$?
  if ((ctx_rc == 3)); then
    if ((${#selectors[@]} > 0)); then
      log_err "Usuario '${target_user}' no está declarado en profiles.yaml."
      return 1
    fi
    log_ok "[✓] usuario '${target_user}' no declarado en profiles.yaml; omitiendo session-sync."
    return 0
  elif ((ctx_rc != 0)); then
    return "$ctx_rc"
  fi

  local -a resolved_pairs=()
  local resolved_out=""
  resolved_out="$(ss_resolve_modules "${selectors[@]}")" || return 1
  if [[ -n $resolved_out ]]; then
    mapfile -t resolved_pairs <<< "$resolved_out"
  fi

  if [[ $list_only == true ]]; then
    if ((${#resolved_pairs[@]} > 0)); then
      printf '%s\n' "${resolved_pairs[@]}"
    fi
    return 0
  fi

  ss_run_selected "$mode" "${resolved_pairs[@]}"
}

if [[ -z ${HAKU_ROOT:-} ]]; then
  HAKU_ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd -P)"
fi
# Load only the lightweight declarative profile/packs helpers (never TMP_ROOT /zt/.tmp
# or root installation stages, so unprivileged/disposable users and CI runners work cleanly).
if ! declare -F packs_resolve_json > /dev/null 2>&1; then
  # shellcheck source=runtime/helper/paths.sh
  # shellcheck disable=SC1091
  source "$HAKU_ROOT/runtime/helper/paths.sh"
  # shellcheck source=runtime/lib/log.sh
  # shellcheck disable=SC1091
  source "$HAKU_RUNTIME_DIR/lib/log.sh"
  # shellcheck source=runtime/lib/user.sh
  # shellcheck disable=SC1091
  source "$HAKU_RUNTIME_DIR/lib/user.sh"
  resolve_invoking_user
  # shellcheck source=runtime/lib/config.sh
  # shellcheck disable=SC1091
  source "$HAKU_RUNTIME_DIR/lib/config.sh"
  config_load
  # shellcheck source=runtime/lib/packs.sh
  # shellcheck disable=SC1091
  source "$HAKU_RUNTIME_DIR/lib/packs.sh"
fi
# shellcheck source=session-sync/lib/context.sh
# shellcheck disable=SC1091
source "$HAKU_ROOT/session-sync/lib/context.sh"
# shellcheck source=session-sync/lib/engine.sh
# shellcheck disable=SC1091
source "$HAKU_ROOT/session-sync/lib/engine.sh"

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  session_sync_main "$@"
fi
