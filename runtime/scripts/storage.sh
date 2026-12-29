#!/usr/bin/env bash
# Command module for stages 1.1 and 1.2: base system packages (acl, git) and
# shared root directory ($ZROOT) convergence via the shared_dir duo.
# The runtime must already be loaded.

set -Eeuo pipefail

storage_main() {
  ensure_base_packages
  ensure_zroot_storage
}
