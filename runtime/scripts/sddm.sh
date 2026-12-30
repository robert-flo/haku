#!/usr/bin/env bash
# Command module for the SDDM stage (--sddm-only).
set -Eeuo pipefail

sddm_main() {
  converge_sddm
}
