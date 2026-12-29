#!/usr/bin/env bash
# Command module for stage 2, the agent stack: the rf-stack-update timer, then
# the haku-subq-setup install. The chezmoi entry calls it after the files are
# applied. The runtime must already be loaded.

set -Eeuo pipefail

stack_main() {
  enable_stack_update_timer
  run_subq_setup
}
