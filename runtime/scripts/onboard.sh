#!/usr/bin/env bash
# Command entry for haku onboarding: help, flags, role, users, privileges,
# stage 0.1 (sudoers, through the workstation-converge duo), stage 0.2a
# (bootstrap tools and GitHub CLI auth), and stage 0.3 (forkhub upstream audit
# and sync). Later stages are not part of this module yet. The runtime must
# already be loaded.

set -Eeuo pipefail

declare -ga UNIQUE_USERS=()

show_help() {
  cat << EOF
haku — Onboarding de máquinas en el Fork Personal de Omarchy

Uso:
  sudo haku [OPCIONES]

Opciones de Rol:
  --padre, --dev        Configura la máquina como Estación de Desarrollo (Modo PADRE / DEV)
                        - Blinda pacman con IgnorePkg = omarchy-dev omarchy-settings-dev
                        - Despliega ${WORKSPACE_DIR} y activa Modo Live con 'omarchy dev link ${DEV_DIR}'
                        - PADRE no corre 'omarchy update': el par -dev viene de ${DEV_DIR} vía
                          'omarchy dev link' y un update desatendido pisaría el código en vivo;
                          actualizá a mano con 'omarchy update' cuando el árbol esté limpio.
  --hija, --client,     Configura la máquina como Cliente de Producción (Modo HIJA)
  --hijas               - Ejecuta ciclo canónico de actualización e instalación
                        - Actualiza paquetes sombreados (pkgrel=99+) con 'omarchy update'
                        - Materializa configs en \$HOME con 'omarchy provision user --force'
                        - Reconcilia paquetes base del sistema con 'omarchy reinstall pkgs'

Opciones Adicionales:
  --users "<u1 u2...>"  Lista adicional de usuarios a verificar/aprovisionar
                        - En PADRE: verifica existencia y pertenencia al grupo ${ADMIN_GROUP}
                        - En HIJA: aprovisiona el entorno de cada usuario con omarchy provision
  --only-user <user>    Con --full, converge todas las capas (01-07) con paridad 100%
                        pero creando y aprovisionando un único perfil de escritorio (ej. niri)
  --skip-fork-sync      Omite la auditoría y sincronización previa de forks contra upstream
                        (equivalente al entorno HAKU_SKIP_FORK_SYNC=1)
  --full                Converge todas las capas
  -n, --dry-run         Simulación: audita y muestra acciones sin modificar el sistema
  -h, --help            Muestra esta ayuda

Variables de Entorno Opcionales:
  ZROOT                 Directorio raíz compartido (default: ${ZROOT})
  OMARCHY_WORKSPACE_DIR Directorio del meta-workspace (default: ${WORKSPACE_DIR})
  PACMAN_CONF           Ruta a pacman.conf (default: ${PACMAN_CONF})
  PACMAN_D              Ruta a pacman.d (default: ${PACMAN_D})

Si no se especifica --padre o --hija, el asistente solicitará el rol de forma interactiva.
EOF
}

require_option_value() {
  local option="$1"
  local value="${2-}"
  local example="$3"

  if [[ $# -lt 2 || -z $value || $value == -* ]]; then
    log_err "La opción ${option} requiere ${example}."
    exit 2
  fi
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --padre | --dev)
        ROLE="padre"
        shift
        ;;
      --hija | --client | --hijas)
        ROLE="hija"
        shift
        ;;
      --users)
        require_option_value --users "${2-}" 'una lista no vacía de usuarios (ej. --users "u1 u2")'
        read -r -a EXTRA_USERS <<< "$2"
        shift 2
        ;;
      --only-user)
        require_option_value --only-user "${2-}" 'un nombre de usuario (ej. --only-user niri)'
        # shellcheck disable=SC2034 # read by later onboarding stages
        ONLY_USER="$2"
        shift 2
        ;;
      --skip-fork-sync)
        # shellcheck disable=SC2034 # read by runtime/lib/forkhub.sh
        SKIP_FORK_SYNC=true
        shift
        ;;
      --full)
        # shellcheck disable=SC2034 # read by later onboarding stages
        FULL_CONVERGENCE=true
        shift
        ;;
      -n | --dry-run)
        DRY_RUN=true
        shift
        ;;
      -h | --help)
        show_help
        exit 0
        ;;
      *)
        log_err "Opción desconocida: $1"
        show_help
        exit 1
        ;;
    esac
  done
}

select_role() {
  local choice=""

  if [[ -n $ROLE ]]; then
    return 0
  fi

  if [[ ! -t 0 ]]; then
    log_err "No se indicó el rol y no hay una terminal para elegirlo. Pasá --padre o --hija."
    exit 1
  fi

  cat << EOF
==========================================================================
         ONBOARDING DE MÁQUINA — ECOSISTEMA OMARCHY PERSONAL FORK
==========================================================================
Cualquier computadora puede asumir rol PADRE o HIJA independientemente del
nombre de usuario configurado en ella.

Selecciona el rol que tendrá este equipo en la flota:

  1) PADRE (Estación de Desarrollo / Modo DEV)
     - PADRE no corre 'omarchy update': el par -dev viene de ${DEV_DIR}
       vía 'omarchy dev link' y un update desatendido pisaría el código en vivo;
       actualizá a mano con 'omarchy update' cuando el árbol esté limpio.
     - Blinda pacman con IgnorePkg = omarchy-dev omarchy-settings-dev
     - Aloja workspace unificado en ${WORKSPACE_DIR} (2770 ${ADMIN_GROUP}) y corre 'dev link'
     - Habilita repositorio [omarchy-personal] firmado

  2) HIJA (Máquina Cliente / Producción)
     - Ejecuta los pasos canónicos completos de fork-docs
     - Actualiza a paquetes sombreados (pkgrel=99+) con 'omarchy update'
     - Materializa launchers y configs con 'omarchy provision user --force'
     - Reconcilia paquetes base ('omarchy reinstall pkgs') y espacios Herdr

==========================================================================
EOF

  while true; do
    if ! read -rp "Ingresa tu opción [1 para Padre, 2 para Hija]: " choice; then
      log_err "No se pudo leer el rol."
      exit 1
    fi
    case "$choice" in
      1)
        ROLE="padre"
        break
        ;;
      2)
        ROLE="hija"
        break
        ;;
      *)
        echo "Opción no válida. Por favor ingresa 1 o 2."
        ;;
    esac
  done
}

collect_unique_users() {
  local -a all=("$INVOKING_USER")

  if ((${#EXTRA_USERS[@]} > 0)); then
    all+=("${EXTRA_USERS[@]}")
  elif ((${#BASE_USERS[@]} > 0)); then
    all+=("${BASE_USERS[@]}")
  fi

  mapfile -t UNIQUE_USERS < <(printf '%s\n' "${all[@]}" | sort -u)
}

user_in_admin_group() {
  local user="$1"
  local groups=""
  local status=0

  groups="$(id -nG "$user")" || {
    log_err "No se pudieron leer los grupos de '$user'."
    exit 1
  }

  grep -qxF "$ADMIN_GROUP" <<< "$(tr ' ' '\n' <<< "$groups")" || status=$?
  if ((status == 0)); then
    return 0
  fi
  if ((status == 1)); then
    return 1
  fi
  log_err "No se pudo comprobar si '$user' pertenece al grupo '${ADMIN_GROUP}'."
  exit 1
}

validate_users() {
  local user=""

  for user in "${UNIQUE_USERS[@]}"; do
    if ! id "$user" > /dev/null; then
      log_err "El usuario '$user' no existe en el sistema."
      exit 1
    fi
    if [[ $ROLE == "padre" ]]; then
      if ! user_in_admin_group "$user"; then
        log_err "En modo PADRE, el usuario '$user' debe pertenecer al grupo '${ADMIN_GROUP}'."
        exit 1
      fi
      log_ok "[✓] ya el usuario '$user' existe y pertenece al grupo ${ADMIN_GROUP}."
    fi
  done
}

require_privileges() {
  if [[ $DRY_RUN == false && $EUID -ne 0 ]]; then
    log_err "Este script requiere privilegios administrativos (ejecutar con sudo)."
    exit 1
  fi
}

onboard_main() {
  parse_args "$@"
  select_role
  printf '\n'
  local mode="${ROLE^^}"
  if [[ -t 1 ]]; then
    mode=$'\e[1;35m'"${ROLE^^}"$'\e[0m'
  fi
  log_info "Iniciando Onboarding en Modo: ${mode} (Dry-run: $DRY_RUN)"
  collect_unique_users
  validate_users
  require_privileges
  converge_sudoers "${UNIQUE_USERS[@]}"
  ensure_bootstrap_tools
  ensure_gh_auth
  sync_forkhub_upstream
}
