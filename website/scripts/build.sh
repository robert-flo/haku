#!/usr/bin/env bash
# Daybook does not copy attachments through a symlinked vault.
# If website/vault is a symlink, build from a real copy and restore the link.
set -euo pipefail
cd "$(dirname "$0")/.."

restore_vault_link() {
  if [ -L vault.symlink-backup ]; then
    rm -rf vault
    mv vault.symlink-backup vault
  fi
}

if [ -L vault ]; then
  trap restore_vault_link EXIT
  mv vault vault.symlink-backup
  mkdir vault
  cp -a vault.symlink-backup/. vault/
fi

npm run daybook:setup
npm run daybook:setup-og
./.daybook/bin/daybook build
npm run test:worker
npm run test:runtime
