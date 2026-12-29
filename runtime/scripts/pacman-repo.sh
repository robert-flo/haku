#!/usr/bin/env bash
# Command module for stages 1.4 and 1.5: omarchy-personal pacman drop-in and
# role-dependent dev flag. The runtime must already be loaded and ROLE set.

set -Eeuo pipefail

pacman_repo_main() {
  ensure_pacman_dropin
  ensure_pacman_dev_flag
}
