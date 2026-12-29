#!/usr/bin/env bash
# Duo packages: the commands haku orchestrates (workstation-converge,
# rf-stack-update, ...). Each duo ships its own Arch packaging repository, and
# duos.yaml names the packages, those repositories, and the remote ref. haku
# delegates ls-remote SHA tracking, cloning, version comparison, and makepkg
# builds to runtime/lib/packaging.sh. The duo logic itself never lives in haku.

set -Eeuo pipefail

# install_duo_package <name> <repo> <ref> installs or upgrades one duo package.
install_duo_package() {
  local name="$1"
  local repo_url="$2"
  local ref="$3"

  ensure_packaging_package "$name" "$repo_url" "$ref"
}

# install_duo_packages installs every duo package from duos.yaml, in order.
install_duo_packages() {
  local entry=""
  local name=""
  local repo_url=""
  local ref=""

  for entry in "${DUO_CATALOG[@]}"; do
    IFS=$'\t' read -r name repo_url ref <<< "$entry"
    install_duo_package "$name" "$repo_url" "$ref"
  done
}
