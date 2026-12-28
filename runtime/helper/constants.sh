#!/usr/bin/env bash
# Domain constants of the haku runtime. They are fixed on purpose: the
# environment cannot override them, because the signing keys and the meta
# repository decide what every machine of the fleet trusts.

set -Eeuo pipefail

# Signing key of the personal pacman repository (ADR 0002 of
# omarchy-personal-repo, ADR-012 of fork-docs). It is not the official Omarchy key.
# shellcheck disable=SC2034 # read by the modules that load the runtime
readonly \
  KEY_ID="E954119B629B58F6" \
  FINGERPRINT="14EDEAC8B295BB30CA6249A9E954119B629B58F6" \
  KEY_URL="https://rf-2027.github.io/omarchy-personal-repo/keys/omarchy-personal-repo.pub.asc"

# Retired key (ADR-012): removed from the keyring while it is still present.
# shellcheck disable=SC2034 # read by the modules that load the runtime
readonly \
  OLD_KEY_ID="76AFFCC217DB9FC4" \
  OLD_FINGERPRINT="CD92AB07B1D24DC9A74EB60E76AFFCC217DB9FC4"

# shellcheck disable=SC2034 # read by the modules that load the runtime
readonly META_REPO_URL="https://github.com/rf-2027/pj-omarchy.git"
