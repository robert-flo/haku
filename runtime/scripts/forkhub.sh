#!/usr/bin/env bash
# Command module for stage 0.3 alone: pre-install fork audit and upstream sync
# via the installed forkhub duo. The chezmoi entry calls it after bootstrap
# (0.2a). The runtime must already be loaded.

set -Eeuo pipefail

forkhub_main() {
  sync_forkhub_upstream
}
