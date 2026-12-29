#!/usr/bin/env bash
# Stage 0.2a of onboarding: bootstrap tools (ravn-git-bare-clone, git-setup)
# and GitHub CLI authentication through git-setup.
#
# Runs after stage 0.1 (sudoers) so makepkg does not prompt for a password.
# makepkg always runs through as_invoker (never as root), build directories
# are tracked in CLEANUP_FILES, and interactive auth checks the controlling
# TTY (/dev/tty) instead of -t 1 so piped logs (e.g. `make install | tee`)
# still allow authentication.

set -Eeuo pipefail

# bootstrap_bin_available <binary> succeeds when binary is executable (path)
# or resolves on PATH (name).
bootstrap_bin_available() {
  local binary="$1"

  if [[ $binary == */* ]]; then
    [[ -x $binary ]]
  else
    command -v "$binary" > /dev/null 2>&1
  fi
}

# ensure_bootstrap_prereqs installs only the missing pacman prerequisite
# packages declared in runtime.bootstrap.prereq_packages. Fails fast on error.
ensure_bootstrap_prereqs() {
  local pkg=""
  local -a missing=()

  for pkg in "${BOOTSTRAP_PREREQ_PACKAGES[@]}"; do
    if ! pacman -Q "$pkg" > /dev/null 2>&1; then
      missing+=("$pkg")
    fi
  done

  if ((${#missing[@]} == 0)); then
    return 0
  fi

  if ! as_root pacman -S --needed --noconfirm "${missing[@]}"; then
    log_err "No se pudieron instalar los prerrequisitos de bootstrap: ${missing[*]}."
    exit 1
  fi
}

# ensure_bootstrap_tool <name> <package> <repo_url> <binary> ensures one
# bootstrap Arch duo is installed. If binary is already available it does
# nothing and leaves CHANGES untouched. Builds always run via as_invoker.
ensure_bootstrap_tool() {
  local name="$1"
  local package="$2"
  local repo_url="$3"
  local binary="$4"
  local build_dir=""

  if bootstrap_bin_available "$binary"; then
    log_ok "[✓] ya ${name} está instalado (${binary})."
    return 0
  fi

  CHANGES=$((CHANGES + 1))
  if [[ $DRY_RUN == "true" ]]; then
    log_change "Falta prerrequisito bootstrap: ${name} desde ${repo_url} (dry-run: no se instala)."
    return 0
  fi

  log_change "Instalando prerrequisito bootstrap: ${name} (${repo_url})..."
  ensure_bootstrap_prereqs

  build_dir="$(as_invoker mktemp -d)"
  CLEANUP_FILES+=("$build_dir")

  if ! as_invoker git clone --quiet --depth 1 "$repo_url" "$build_dir/$package"; then
    log_err "No se pudo clonar el empaquetado de ${name} desde ${repo_url}."
    exit 1
  fi

  # makepkg must never run as root; sudoers (0.1) already grants NOPASSWD.
  if ! (cd "$build_dir/$package" && as_invoker makepkg --syncdeps --install --needed --noconfirm); then
    log_err "No se pudo construir e instalar ${name} con makepkg."
    exit 1
  fi

  if ! bootstrap_bin_available "$binary"; then
    log_err "No se pudo instalar ${name} (${binary} no quedó disponible)."
    exit 1
  fi
  log_ok "[✓] ${name} instalado correctamente."
}

# ensure_bootstrap_tools installs every bootstrap tool from runtime.json, in
# declared order.
ensure_bootstrap_tools() {
  local name=""
  local package=""
  local repo_url=""
  local binary=""

  for name in "${BOOTSTRAP_TOOL_ORDER[@]}"; do
    package="$(setting "runtime.bootstrap.tools.${name}.package")" || exit 1
    repo_url="$(setting "runtime.bootstrap.tools.${name}.repo_url")" || exit 1
    binary="$(setting "runtime.bootstrap.tools.${name}.binary")" || exit 1
    ensure_bootstrap_tool "$name" "$package" "$repo_url" "$binary"
  done
}

# has_controlling_tty checks stdin and the configured controlling terminal
# device (/dev/tty by default) rather than -t 1, because `make install | tee`
# redirects stdout even when a controlling terminal is attached.
has_controlling_tty() {
  [[ -t 0 ]] && (: <> "$BOOTSTRAP_TTY") 2> /dev/null
}

# ensure_gh_auth verifies GitHub CLI authentication for INVOKING_USER and,
# when unauthenticated, launches git-setup interactively attached to
# BOOTSTRAP_TTY. Aborts when non-interactive or when authentication still fails.
ensure_gh_auth() {
  if as_invoker "$BOOTSTRAP_GH_BIN" auth status > /dev/null 2>&1; then
    log_ok "[✓] ya GitHub CLI está autenticado para '${INVOKING_USER}'."
    return 0
  fi

  CHANGES=$((CHANGES + 1))
  if [[ $DRY_RUN == "true" ]]; then
    log_change "GitHub CLI no autenticado para '${INVOKING_USER}' (dry-run: se lanzaría '${BOOTSTRAP_GIT_SETUP_BIN} ${BOOTSTRAP_GIT_SETUP_SUBCOMMAND}')."
    return 0
  fi

  if ! bootstrap_bin_available "$BOOTSTRAP_GIT_SETUP_BIN"; then
    log_err "No se encontró ${BOOTSTRAP_GIT_SETUP_BIN}. Instalá el paquete git-setup antes de autenticar GitHub CLI."
    exit 1
  fi

  if ! has_controlling_tty; then
    log_err "GitHub CLI no autenticado y no hay TTY para lanzar '${BOOTSTRAP_GIT_SETUP_BIN}'."
    log_err "Ejecutá '${BOOTSTRAP_GIT_SETUP_BIN} ${BOOTSTRAP_GIT_SETUP_SUBCOMMAND}' manualmente y relanzá la instalación."
    exit 1
  fi

  log_info "GitHub CLI no autenticado. Lanzando '${BOOTSTRAP_GIT_SETUP_BIN} ${BOOTSTRAP_GIT_SETUP_SUBCOMMAND}' para configurar la sesión..."
  if ! as_invoker "$BOOTSTRAP_GIT_SETUP_BIN" "$BOOTSTRAP_GIT_SETUP_SUBCOMMAND" < "$BOOTSTRAP_TTY"; then
    log_info "Reintentando con menú interactivo de ${BOOTSTRAP_GIT_SETUP_BIN}..."
    if ! as_invoker "$BOOTSTRAP_GIT_SETUP_BIN" < "$BOOTSTRAP_TTY"; then
      log_err "${BOOTSTRAP_GIT_SETUP_BIN} terminó con error. GitHub CLI es requerido para continuar la instalación."
      log_err "Volvé a ejecutar '${BOOTSTRAP_GIT_SETUP_BIN}' y relanzá la instalación."
      exit 1
    fi
  fi

  if ! as_invoker "$BOOTSTRAP_GH_BIN" auth status > /dev/null 2>&1; then
    log_err "GitHub CLI sigue sin autenticarse tras ejecutar ${BOOTSTRAP_GIT_SETUP_BIN}."
    log_err "Completá la autenticación con '${BOOTSTRAP_GIT_SETUP_BIN} ${BOOTSTRAP_GIT_SETUP_SUBCOMMAND}' (o '${BOOTSTRAP_GH_BIN} auth login -h github.com') y relanzá la instalación."
    exit 1
  fi
  log_ok "[✓] GitHub CLI autenticado correctamente para '${INVOKING_USER}'."
}
