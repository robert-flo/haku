#!/usr/bin/env bash
# Command module for stages 1.6–1.8: pre-refresh pacman hook, pacman.conf
# convergence, and conditional pacman -Sy sync. The runtime must already be
# loaded.

set -Eeuo pipefail

pacman_hook_main() {
  ensure_pacman_hook
  converge_pacman_conf
  sync_pacman_db
}
