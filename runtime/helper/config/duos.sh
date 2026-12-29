#!/usr/bin/env bash
# duos.yaml: the duo packages haku installs, in order. Each element is
# "<name><TAB><packaging repo><TAB><remote ref>".

set -Eeuo pipefail

# shellcheck disable=SC2034 # read by runtime/lib/duos.sh
declare -ga DUO_CATALOG=()
config_array DUO_CATALOG duos name repo ref || return 1
