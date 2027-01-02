#!/usr/bin/env bash
# Shared packaging helper for duos and bootstrap tools.
#
# Checks the remote packaging commit with `git ls-remote <repo> <ref>` before
# cloning anything. A package is cloned and built with makepkg only when it is
# missing (pacman -Q) or when the remote SHA differs from the last recorded SHA
# stored under PACKAGING_STATE_DIR. When cloning is needed, vercmp still decides
# whether the PKGBUILD version is newer than the installed package, and the
# remote SHA is recorded after either a successful build or an up-to-date check.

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

# packaging_bin_available <binary> succeeds when binary is executable (path)
# or resolves on PATH (name).
packaging_bin_available() {
  local binary="$1"

  if [[ $binary == */* ]]; then
    [[ -x $binary ]]
  else
    command -v "$binary" > /dev/null 2>&1
  fi
}

# packaging_state_file <name> prints the state file path for package name.
packaging_state_file() {
  printf '%s/%s.sha\n' "$PACKAGING_STATE_DIR" "$1"
}

# packaging_read_sha <name> prints the last recorded remote SHA, or nothing.
packaging_read_sha() {
  local state_file=""

  state_file="$(packaging_state_file "$1")"
  [[ -f $state_file ]] || return 0
  printf '%s\n' "$(< "$state_file")"
}

# packaging_write_sha <name> <sha> records the remote SHA for package name
# owned by the invoking user.
packaging_write_sha() {
  local name="$1"
  local sha="$2"
  local state_file=""

  state_file="$(packaging_state_file "$name")"
  as_invoker mkdir -p -- "$PACKAGING_STATE_DIR"
  printf '%s\n' "$sha" | as_invoker tee "$state_file" > /dev/null
}

# packaging_remote_sha <repo_url> <ref> prints the remote commit SHA without
# cloning the repository. Returns non-zero if ls-remote fails or returns empty.
packaging_remote_sha() {
  local repo_url="$1"
  local ref="$2"
  local output=""
  local sha=""

  output="$(as_invoker git ls-remote -- "$repo_url" "$ref" 2> /dev/null)" || return 1
  sha="${output%%[[:space:]]*}"
  [[ -n $sha ]] || return 1
  printf '%s\n' "$sha"
}

# packaging_clone_ref <repo_url> <ref> <dest> clones repo_url honoring ref.
# HEAD keeps the fast shallow default-branch clone; branches/tags use
# --branch; explicit commit SHAs fall back to clone + checkout.
packaging_clone_ref() {
  local repo_url="$1"
  local ref="$2"
  local dest="$3"
  local target_ref=""

  if [[ $ref == "HEAD" || -z $ref ]]; then
    as_invoker git clone --quiet --depth 1 "$repo_url" "$dest"
    return $?
  fi

  case "$ref" in
    refs/heads/*) target_ref="${ref#refs/heads/}" ;;
    refs/tags/*) target_ref="${ref#refs/tags/}" ;;
    *) target_ref="$ref" ;;
  esac

  if as_invoker git clone --quiet --depth 1 --branch "$target_ref" "$repo_url" "$dest" 2> /dev/null; then
    return 0
  fi
  as_invoker git clone --quiet "$repo_url" "$dest" &&
    as_invoker git -C "$dest" checkout --quiet "$target_ref"
}

# ensure_packaging_package <name> <repo_url> <ref> [before_clone_fn] [expected_bin]
# ensures one Arch packaging repository is installed and up to date.
#   - Queries remote SHA via `git ls-remote` (also in dry-run).
#   - If ls-remote fails and the package is installed: logs [WARN], leaves
#     CHANGES unchanged, and returns 0. If missing: logs [ERROR] and aborts.
#   - If installed and remote SHA matches recorded SHA: skips clone and build.
#   - In dry-run: counts CHANGES +1 and logs [CAMBIO] without cloning or
#     writing state.
#   - Otherwise runs optional before_clone_fn, clones, compares PKGBUILD with
#     vercmp, builds with makepkg only when missing or newer, checks optional
#     expected_bin, and records the remote SHA.
ensure_packaging_package() {
  local name="$1"
  local repo_url="$2"
  local ref="$3"
  local before_clone_fn="${4:-}"
  local expected_bin="${5:-}"
  local current=""
  local remote_sha=""
  local ls_remote_ok=1
  local recorded_sha=""
  local build_dir=""
  local wanted=""

  current="$(installed_version "$name")"
  remote_sha="$(packaging_remote_sha "$repo_url" "$ref")" || ls_remote_ok=0

  if ((ls_remote_ok == 0)); then
    if [[ -n $current ]]; then
      log_warn "No se pudo consultar el remoto de ${name} (${repo_url} ${ref}); ${name} ${current} sigue instalado."
      return 0
    fi
    log_err "No se pudo consultar el remoto de ${name} (${repo_url} ${ref}) y el paquete no está instalado."
    exit 1
  fi

  recorded_sha="$(packaging_read_sha "$name")"
  if [[ -n $current && $remote_sha == "$recorded_sha" ]]; then
    log_ok "[✓] ${name} ${current} ya está instalado."
    return 0
  fi

  if [[ $DRY_RUN == "true" ]]; then
    CHANGES=$((CHANGES + 1))
    if [[ -z $current ]]; then
      log_change "${name} no instalado → remoto ${remote_sha:0:12} (dry-run: no se clona ni instala)."
    else
      log_change "${name} ${current} con SHA remoto nuevo ${remote_sha:0:12} (dry-run: no se clona ni instala)."
    fi
    return 0
  fi

  if [[ -n $before_clone_fn ]]; then
    "$before_clone_fn"
  fi

  build_dir="$(as_invoker mktemp -d)"
  CLEANUP_FILES+=("$build_dir")

  if ! packaging_clone_ref "$repo_url" "$ref" "$build_dir/$name"; then
    log_err "No se pudo clonar el empaquetado de ${name} desde ${repo_url} (${ref})."
    exit 1
  fi
  local pkg_dir="$build_dir/$name"
  if [[ ! -f "$pkg_dir/PKGBUILD" && -f "$pkg_dir/pkgbuilds/$name/PKGBUILD" ]]; then
    pkg_dir="$pkg_dir/pkgbuilds/$name"
  fi
  wanted="$(pkgbuild_version "$pkg_dir")"

  if [[ -n $current ]] && (($(vercmp "$current" "$wanted") >= 0)); then
    packaging_write_sha "$name" "$remote_sha"
    log_ok "[✓] ${name} ${current} ya está instalado."
    return 0
  fi

  CHANGES=$((CHANGES + 1))
  log_change "Instalando ${name} ${wanted} desde ${repo_url}..."
  if ! (cd "$pkg_dir" && as_invoker makepkg --syncdeps --install --needed --noconfirm); then
    log_err "No se pudo construir e instalar ${name} con makepkg."
    exit 1
  fi

  if [[ -n $expected_bin ]] && ! packaging_bin_available "$expected_bin"; then
    log_err "No se pudo instalar ${name} (${expected_bin} no quedó disponible)."
    exit 1
  fi

  packaging_write_sha "$name" "$remote_sha"
  log_ok "[✓] ${name} instalado correctamente."
}
