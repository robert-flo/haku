#!/usr/bin/env bash
# Command module for the hardware stage (--hardware-only).
set -Eeuo pipefail

hardware_main() {
  converge_hardware
}
