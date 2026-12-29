#!/usr/bin/env bash
# Command module for stage 1.3: pacman GPG keyring setup and retired key
# cleanup (ADR-012). The runtime must already be loaded.

set -Eeuo pipefail

keyring_main() {
  ensure_signing_key
  remove_retired_key
}
