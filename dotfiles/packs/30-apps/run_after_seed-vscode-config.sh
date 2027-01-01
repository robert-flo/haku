#!/usr/bin/env bash
# Invoca el sembrador empaquetado de VS Code (paquete vscode-config / aur-vscode-config)
# de forma idempotente y sin sudo para el usuario actual.
set -euo pipefail

if ! command -v seed-vscode-config >/dev/null 2>&1; then
  exit 0
fi

seed-vscode-config || true
