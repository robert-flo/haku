#!/usr/bin/env bash
# Command module for the duo packages alone. The chezmoi entry calls it before
# the sudoers stage, because that stage needs workstation-converge installed.
# The runtime must already be loaded.

set -Eeuo pipefail

duos_main() {
  install_duo_packages
}
