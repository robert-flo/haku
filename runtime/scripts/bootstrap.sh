#!/usr/bin/env bash
# Command module for stage 0.2a alone: bootstrap tools (ravn-git-bare-clone,
# git-setup) and GitHub CLI authentication through git-setup. The chezmoi entry
# calls it after sudoers (0.1). The runtime must already be loaded.

set -Eeuo pipefail

bootstrap_main() {
  ensure_bootstrap_tools
  ensure_gh_auth
}
