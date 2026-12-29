#!/usr/bin/env bash
# Stage 1.3 of onboarding: pacman GPG keyring for the omarchy-personal
# repository. Verifies the active signing key fingerprint strictly, installs
# and locally signs the key only when absent, and removes the retired key
# (ADR-012) if still present.

set -Eeuo pipefail

# Ensures required keyring tools are available before inspecting or mutating.
require_keyring_tools() {
  if ! command -v pacman-key > /dev/null 2>&1; then
    log_err "No se encontró pacman-key en el PATH."
    exit 1
  fi

  if ! command -v gpg > /dev/null 2>&1; then
    log_err "No se encontró gpg en el PATH."
    exit 1
  fi
}

# Prints the primary fingerprint of an ASCII-armored public key file, or empty
# if the file cannot be read or contains no fingerprint record.
key_file_fingerprint() {
  local key_file="$1"

  gpg --show-keys --with-colons --with-fingerprint "$key_file" 2> /dev/null |
    awk -F: '/^fpr:/{print $10; exit}' || true
}

# Checks that a candidate key file matches FINGERPRINT exactly.
verify_key_file_fingerprint() {
  local key_file="$1"
  local extracted_fpr=""

  extracted_fpr="$(key_file_fingerprint "$key_file")"
  if [[ $extracted_fpr != "$FINGERPRINT" ]]; then
    log_err "Huella de clave GPG inválida en ${key_file}: ${extracted_fpr:-vacía} (esperada: ${FINGERPRINT})."
    exit 1
  fi
}

# Resolves the signing key source in order: VENDORED_KEY first, then KEY_URL
# download (skipped in DRY_RUN). Prints the local path on stdout, or empty if
# DRY_RUN would need to download KEY_URL.
resolve_signing_key_source() {
  local tmp_key=""

  if [[ -f $VENDORED_KEY && "$(key_file_fingerprint "$VENDORED_KEY")" == "$FINGERPRINT" ]]; then
    printf '%s\n' "$VENDORED_KEY"
    return 0
  fi

  if [[ $DRY_RUN == "true" ]]; then
    return 0
  fi

  if ! command -v curl > /dev/null 2>&1; then
    log_err "No se encontró curl para descargar la clave GPG desde ${KEY_URL}."
    exit 1
  fi

  tmp_key="$(mktemp "${TMPDIR:-/tmp}/omarchy-key.XXXXXX.asc")"
  CLEANUP_FILES+=("$tmp_key")
  curl -fsSL "$KEY_URL" -o "$tmp_key"
  verify_key_file_fingerprint "$tmp_key"
  printf '%s\n' "$tmp_key"
}

# Stage 1.3a: ensures the active signing key is present and trusted with the
# exact expected fingerprint. Aborts if the key is already in the keyring with
# a different fingerprint.
ensure_signing_key() {
  local existing_fpr=""
  local key_source=""

  require_keyring_tools

  if pacman-key --list-keys "$KEY_ID" > /dev/null 2>&1; then
    existing_fpr="$(pacman-key --finger "$KEY_ID" 2> /dev/null | tr -d '[:space:]')"
    if [[ $existing_fpr != *"$FINGERPRINT"* ]]; then
      log_err "La clave GPG ${KEY_ID} en el llavero no coincide con la huella esperada ${FINGERPRINT}."
      exit 1
    fi
    log_ok "[✓] ya la clave GPG personal (${KEY_ID}) está confiada con huella correcta."
    return 0
  fi

  key_source="$(resolve_signing_key_source)"
  if [[ -n $key_source ]]; then
    verify_key_file_fingerprint "$key_source"
    log_change "[CAMBIO] Añadiendo y firmando clave GPG personal (${KEY_ID})..."
    CHANGES=$((CHANGES + 1))
    run as_root pacman-key --add "$key_source"
    run as_root pacman-key --lsign-key "$FINGERPRINT"
  else
    log_change "[CAMBIO] Se obtendría la clave GPG desde ${KEY_URL} y se firmaría con pacman-key --lsign-key ${FINGERPRINT}"
    CHANGES=$((CHANGES + 1))
    run pacman-key --add "$KEY_URL"
    run pacman-key --lsign-key "$FINGERPRINT"
  fi
}

# Stage 1.3b: removes the retired signing key (ADR-012) if still present.
remove_retired_key() {
  require_keyring_tools

  if pacman-key --list-keys "$OLD_FINGERPRINT" > /dev/null 2>&1; then
    log_change "[CAMBIO] Eliminando del llavero la clave retirada (${OLD_KEY_ID})..."
    CHANGES=$((CHANGES + 1))
    run as_root pacman-key --delete "$OLD_FINGERPRINT"
  else
    log_ok "[✓] ya la clave retirada (${OLD_KEY_ID}) no está en el llavero."
  fi
}
