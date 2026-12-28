#!/usr/bin/env bash
# Runs every test case under tests/cases in a fresh process. The first case
# that fails aborts the run.

set -Eeuo pipefail

tests_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

main() {
  local case_file=""
  for case_file in "$tests_dir"/cases/test-*.sh; do
    printf '\n▸ %s\n' "${case_file##*/}"
    bash "$case_file"
  done
  printf '\n✓ all test cases passed\n'
}

main "$@"
