#!/usr/bin/env bash
# Command module for the users provisioning stage (before sudoers).
# The chezmoi entry calls it with no flags; users come from workstation.yaml.

set -Eeuo pipefail

users_main() {
  converge_users "${BASE_USERS[@]}"
}
