#!/usr/bin/env bash
# Golden contract for resolved runtime configuration: verifies that every
# resolved value stays byte-identical to tests/fixtures/config-golden.txt
# across default and override scenarios.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

fixture="$TESTS_DIR/fixtures/config-golden.txt"

dump_scenario() {
  local name="$1"
  shift

  printf '# scenario: %s\n' "$name"
  env \
    -u ZROOT \
    -u PACMAN_CONF \
    -u PACMAN_D \
    -u SUDOERS_D \
    -u FORKHUB_CONF_DIR \
    -u OMARCHY_WORKSPACE_DIR \
    -u DEV_DIR \
    -u RF_DOTFILES_DIR \
    -u FORKHUB_BIN \
    -u FORKHUB_REPO_CONFS \
    -u SECRETS_UNLOCK_BIN \
    -u WORKSTATION_CONVERGE_BIN \
    -u BOOTSTRAP_GH_BIN \
    -u BOOTSTRAP_GIT_SETUP_BIN \
    -u BOOTSTRAP_TTY \
    -u STACK_UPDATE_TIMER \
    -u SUBQ_SETUP_REPO_URL \
    -u RF_SUBQ_SETUP_DIR \
    -u SUBQ_SETUP_TARGET \
    -u RF_OMARCHY_PREFLIGHT_ENABLED \
    -u RF_OMARCHY_USER \
    -u RF_OMARCHY_UPDATE_COMMAND \
    -u RF_OMARCHY_LOGIN_BIN \
    -u VENDORED_KEY \
    -u RF_TMP_ROOT \
    -u HAKU_CONFIG_FILE \
    -u HAKU_DATA_DIR \
    "$@" \
    bash "$TESTS_DIR/lib/config-dump.sh"
}

dump_all_scenarios() {
  dump_scenario "default"
  printf '\n'
  dump_scenario "zroot" ZROOT=/sb
  printf '\n'
  dump_scenario "zroot-workspace" ZROOT=/sb OMARCHY_WORKSPACE_DIR=/w
  printf '\n'
  dump_scenario "env-overrides" \
    VENDORED_KEY=README.md \
    RF_TMP_ROOT=/sb/tmp \
    SUDOERS_D=/sb/sudoers.d \
    RF_SUBQ_SETUP_DIR=/sb/subq-setup
}

if [[ ${1:-} == "--dump" ]]; then
  dump_all_scenarios
  exit 0
fi

assert_exists "golden fixture exists" "$fixture"

actual="$SANDBOX/config-golden.actual.txt"
dump_all_scenarios > "$actual"

if ! diff_out="$(diff -u "$fixture" "$actual")"; then
  printf '%s\n' "$diff_out" >&2
  fail "resolved configuration differs from tests/fixtures/config-golden.txt"
fi
pass "resolved configuration matches golden fixture across all scenarios"
