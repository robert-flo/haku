#!/usr/bin/env bash
# Duo packages: the commands haku orchestrates (workstation-converge,
# rf-stack-update, ...). Each duo ships its own Arch packaging repository, and
# duos.yaml names both the packages and those repositories. haku clones the
# packaging repository, compares its PKGBUILD version with the installed
# package, and builds it with makepkg only when it is missing or older. The
# duo logic itself never lives in haku.

set -Eeuo pipefail

# pkgbuild_version <dir> prints [epoch:]pkgver-pkgrel of the PKGBUILD in dir.
pkgbuild_version() {
  local dir="$1"

  # The subshell keeps the PKGBUILD variables out of the runtime.
  # shellcheck disable=SC1091,SC2154 # the PKGBUILD comes from the packaging repository
  (source "$dir/PKGBUILD" && printf '%s%s-%s\n' "${epoch:+$epoch:}" "$pkgver" "$pkgrel")
}

# installed_version <package> prints the installed version, or nothing when
# the package is not installed.
installed_version() {
  local line=""

  line="$(pacman -Q "$1" 2> /dev/null)" || return 0
  printf '%s\n' "${line#* }"
}

# install_duo_package <name> <repo> installs or upgrades one duo package. An
# installed version equal to or newer than the PKGBUILD stays as it is. A clone
# or build that fails aborts.
install_duo_package() {
  local name="$1"
  local repo_url="$2"
  local build_dir=""
  local wanted=""
  local current=""

  build_dir="$(as_invoker mktemp -d)"
  CLEANUP_FILES+=("$build_dir")

  if ! as_invoker git clone --quiet --depth 1 "$repo_url" "$build_dir/$name"; then
    log_err "No se pudo clonar el empaquetado de $name desde $repo_url."
    exit 1
  fi
  wanted="$(pkgbuild_version "$build_dir/$name")"
  current="$(installed_version "$name")"

  if [[ -n $current ]] && (($(vercmp "$current" "$wanted") >= 0)); then
    log_ok "[✓] $name $current ya está instalado."
    return 0
  fi

  CHANGES=$((CHANGES + 1))
  if [[ $DRY_RUN == "true" ]]; then
    log_change "$name ${current:-no instalado} → $wanted (dry-run: no se instala)."
    return 0
  fi
  log_change "Instalando $name $wanted desde $repo_url..."
  (cd "$build_dir/$name" && as_invoker makepkg --syncdeps --install --needed --noconfirm)
}

# install_duo_packages installs every duo package from duos.yaml, in order.
install_duo_packages() {
  local entry=""
  local name=""
  local repo_url=""

  for entry in "${DUO_CATALOG[@]}"; do
    IFS=$'\t' read -r name repo_url <<< "$entry"
    install_duo_package "$name" "$repo_url"
  done
}
