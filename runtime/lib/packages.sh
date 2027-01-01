#!/usr/bin/env bash
# Stage 1.08: SSoT package reconciler driven by assets/packages.json.
# Replicates 100% of rf-dotfiles run_onchange_before_01-install-packages.sh:
#   - official + personal pacman packages (supports repo/pkg prefixes)
#   - pending herdr upgrade check (pacman -Qu herdr)
#   - AUR packages via yay (as invoking non-root user)
#   - default JVM java-21-openjdk via archlinux-java
#   - shared /z/wallpaper-collection git clone (wheel, g+rwX, g+s)

set -Eeuo pipefail

_pkgs_pacman() {
  if [[ -n ${PACKAGES_PACMAN_BIN:-} ]]; then
    "$PACKAGES_PACMAN_BIN" "$@"
  else
    pacman "$@"
  fi
}

_pkgs_pacman_root() {
  if [[ -n ${PACKAGES_PACMAN_BIN:-} ]]; then
    "$PACKAGES_PACMAN_BIN" "$@"
  else
    as_root pacman "$@"
  fi
}

_pkgs_yay() {
  if [[ -n ${PACKAGES_YAY_BIN:-} ]]; then
    "$PACKAGES_YAY_BIN" "$@"
  else
    as_invoker yay "$@"
  fi
}

_pkgs_archlinux_java() {
  if [[ -n ${PACKAGES_JAVA_BIN:-} ]]; then
    "$PACKAGES_JAVA_BIN" "$@"
  else
    archlinux-java "$@"
  fi
}

_pkgs_archlinux_java_root() {
  if [[ -n ${PACKAGES_JAVA_BIN:-} ]]; then
    "$PACKAGES_JAVA_BIN" "$@"
  else
    as_root archlinux-java "$@"
  fi
}

_pkgs_git_root() {
  if [[ -n ${PACKAGES_GIT_BIN:-} ]]; then
    "$PACKAGES_GIT_BIN" "$@"
  else
    as_root git "$@"
  fi
}

_pkgs_installed() {
  _pkgs_pacman -Qi "${1##*/}" > /dev/null 2>&1
}

_pkgs_reconcile_pacman() {
  local manifest="$1" pkg=""
  local -a missing=()

  while IFS= read -r pkg; do
    [[ -n $pkg ]] || continue
    if ! _pkgs_installed "$pkg"; then
      if _pkgs_pacman -Si "$pkg" > /dev/null 2>&1; then
        missing+=("$pkg")
      else
        log_err "packages: '${pkg}' no está instalado y pacman -Si no lo encuentra."
        return 1
      fi
    fi
  done < <(jq -r '.packages.official[]?, .packages.personal[]?' "$manifest")

  if _pkgs_pacman -Qu herdr > /dev/null 2>&1; then
    missing+=("herdr")
  fi
  if _pkgs_installed ravn-webapps && _pkgs_pacman -Qu ravn-webapps > /dev/null 2>&1; then
    missing+=("ravn-webapps")
  fi

  if ((${#missing[@]} == 0)); then
    log_ok "[✓] Todos los paquetes oficiales y personales están al día."
    return 0
  fi

  log_change "[CAMBIO] Instalando ${#missing[@]} paquete(s) vía pacman: ${missing[*]}"
  CHANGES=$((CHANGES + ${#missing[@]}))
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    return 0
  fi
  _pkgs_pacman_root -S --needed --noconfirm "${missing[@]}"
}

_pkgs_reconcile_aur() {
  local manifest="$1" pkg=""
  local -a missing=()

  if [[ -z ${PACKAGES_YAY_BIN:-} ]] && ! command -v yay > /dev/null 2>&1; then
    log_ok "[✓] yay no disponible; omitiendo paquetes AUR."
    return 0
  fi

  while IFS= read -r pkg; do
    [[ -n $pkg ]] || continue
    if ! _pkgs_installed "$pkg"; then
      missing+=("$pkg")
    fi
  done < <(jq -r '.packages.aur[]?' "$manifest")

  if ((${#missing[@]} == 0)); then
    log_ok "[✓] Todos los paquetes AUR requeridos están al día."
    return 0
  fi

  log_change "[CAMBIO] Instalando ${#missing[@]} paquete(s) AUR vía yay: ${missing[*]}"
  CHANGES=$((CHANGES + ${#missing[@]}))
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    return 0
  fi
  _pkgs_yay -S --needed --noconfirm "${missing[@]}"
}

_pkgs_ensure_java21() {
  local jvm_dir="${PACKAGES_JAVA21_DIR:-/usr/lib/jvm/java-21-openjdk}"
  local cur_java=""

  if [[ -z ${PACKAGES_JAVA_BIN:-} ]] && ! command -v archlinux-java > /dev/null 2>&1; then
    return 0
  fi
  [[ -d $jvm_dir ]] || return 0

  cur_java="$(_pkgs_archlinux_java get 2> /dev/null || true)"
  if [[ $cur_java == "java-21-openjdk" ]]; then
    log_ok "[✓] Java 21 ya es el entorno JVM por defecto."
    return 0
  fi

  log_change "[CAMBIO] Configurando java-21-openjdk como JVM por defecto..."
  CHANGES=$((CHANGES + 1))
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    return 0
  fi
  _pkgs_archlinux_java_root set java-21-openjdk 2> /dev/null || true
}

_pkgs_ensure_wallpapers() {
  local dir="${PACKAGES_WALLPAPER_DIR:-/z/wallpaper-collection}"
  local repo="${PACKAGES_WALLPAPER_REPO:-https://github.com/robert-flo/wallpaper-collection.git}"

  if [[ -d "${dir}/.git" ]]; then
    log_ok "[✓] Repositorio de wallpapers presente en ${dir}."
    return 0
  fi

  log_change "[CAMBIO] Clonando repositorio central de wallpapers en ${dir}..."
  CHANGES=$((CHANGES + 1))
  if [[ ${DRY_RUN:-false} == "true" ]]; then
    return 0
  fi

  if [[ -n ${PACKAGES_GIT_BIN:-} ]]; then
    mkdir -p "$dir"
    _pkgs_git_root clone --depth 1 "$repo" "$dir" || true
  else
    as_root mkdir -p "$dir" 2> /dev/null || true
    _pkgs_git_root clone --depth 1 "$repo" "$dir" || true
    as_root chgrp -R wheel "$dir" 2> /dev/null || true
    as_root chmod -R g+rwX "$dir" 2> /dev/null || true
    as_root chmod g+s "$dir" 2> /dev/null || true
  fi
}

converge_packages() {
  local manifest="${PACKAGES_FILE:-${HAKU_ROOT}/assets/packages.json}"

  if [[ ${RF_SKIP_SYSTEM_PACKAGES:-0} == "1" ]]; then
    log_ok "[✓] Reconciliación de packages.json omitida (RF_SKIP_SYSTEM_PACKAGES=1)."
    return 0
  fi

  if [[ ! -f $manifest ]]; then
    log_err "Manifiesto de paquetes no encontrado: ${manifest}"
    return 1
  fi

  if ! command -v jq > /dev/null 2>&1; then
    log_err "jq es requerido para leer ${manifest}."
    return 1
  fi

  if [[ -z ${PACKAGES_PACMAN_BIN:-} ]] && ! command -v pacman > /dev/null 2>&1; then
    log_ok "[✓] pacman no disponible; omitiendo reconciliación de paquetes."
    return 0
  fi

  _pkgs_reconcile_pacman "$manifest"
  _pkgs_reconcile_aur "$manifest"
  _pkgs_ensure_java21
  _pkgs_ensure_wallpapers
}
