#!/usr/bin/env bash
# secrets.yaml: how haku calls the aur-secrets duo.

set -Eeuo pipefail

# shellcheck disable=SC2034 # read by the modules that load the runtime
SECRETS_UNLOCK_BIN="$(config_get --env SECRETS_UNLOCK_BIN secrets.bin)" || return 1
