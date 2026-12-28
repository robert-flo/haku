#!/usr/bin/env bash
# Domain constants of the haku runtime. Their values live in the editable
# settings file, and they are fixed on purpose: the environment cannot
# override them, because the signing keys and the meta repository decide what
# every machine of the fleet trusts.

set -Eeuo pipefail

# Signing key of the personal pacman repository (ADR 0002 of
# omarchy-personal-repo, ADR-012 of fork-docs). It is not the official Omarchy key.
# shellcheck disable=SC2034 # read by the modules that load the runtime
KEY_ID="$(setting runtime.signing_key.key_id)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
FINGERPRINT="$(setting runtime.signing_key.fingerprint)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
KEY_URL="$(setting runtime.signing_key.key_url)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
readonly KEY_ID FINGERPRINT KEY_URL

# Retired key (ADR-012): removed from the keyring while it is still present.
# shellcheck disable=SC2034 # read by the modules that load the runtime
OLD_KEY_ID="$(setting runtime.retired_key.key_id)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
OLD_FINGERPRINT="$(setting runtime.retired_key.fingerprint)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
readonly OLD_KEY_ID OLD_FINGERPRINT

# shellcheck disable=SC2034 # read by the modules that load the runtime
META_REPO_URL="$(setting runtime.meta_repo_url)" || return 1
# shellcheck disable=SC2034 # read by the modules that load the runtime
readonly META_REPO_URL
