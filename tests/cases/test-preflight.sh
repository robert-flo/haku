#!/usr/bin/env bash
# Omarchy preflight: make install runs the Omarchy update as the dedicated
# Omarchy user before applying anything. A stub stands in for the login
# command, so no update runs and no sudo session opens.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

stub_dir="$SANDBOX/preflight-bin"
calls="$SANDBOX/preflight.calls"
mkdir -p -- "$stub_dir"
login_bin="$(with_runtime -u RF_OMARCHY_LOGIN_BIN <<< 'config_get omarchy_preflight.login_bin')"

cat > "$stub_dir/$login_bin" << 'EOF'
#!/usr/bin/env bash
printf 'login %s\n' "$*" >> "$STUB_CALLS"
exit "${STUB_LOGIN_STATUS:-0}"
EOF
cat > "$stub_dir/preflight-update-stub" << 'EOF'
#!/usr/bin/env bash
printf 'direct %s\n' "$(id -un)" >> "$STUB_CALLS"
exit "${STUB_UPDATE_STATUS:-0}"
EOF
chmod +x "$stub_dir/$login_bin" "$stub_dir/preflight-update-stub"

# The login path needs an Omarchy user that exists and differs from the
# caller, so it does not depend on an omarchy account on the machine.
login_user=root
if [[ $(id -un) == "$login_user" ]]; then
  login_user=nobody
fi

entry="$HAKU_ROOT/runtime/scripts/preflight.sh"

run_entry() {
  rm -f -- "$calls"
  touch -- "$calls"
  capture env "$@" PATH="$stub_dir:$PATH" STUB_CALLS="$calls" bash "$entry"
}

run_entry RF_OMARCHY_USER="$login_user" RF_OMARCHY_UPDATE_COMMAND=preflight-update-stub
assert_status "the update runs through the login command" 0
assert_eq "login command arguments" "login -i -u $login_user preflight-update-stub" "$(< "$calls")"

run_entry RF_OMARCHY_USER="$(id -un)" RF_OMARCHY_UPDATE_COMMAND=preflight-update-stub
assert_status "the Omarchy user runs the update directly" 0
assert_eq "direct run" "direct $(id -un)" "$(< "$calls")"

run_entry RF_OMARCHY_USER=no-such-omarchy-user RF_OMARCHY_UPDATE_COMMAND=preflight-update-stub
assert_status "a missing Omarchy user aborts" 1
assert_stderr_has "missing user message" "no-such-omarchy-user does not exist"
assert_eq "missing user runs nothing" "" "$(< "$calls")"

run_entry STUB_LOGIN_STATUS=3 RF_OMARCHY_USER="$login_user" RF_OMARCHY_UPDATE_COMMAND=preflight-update-stub
assert_status "a failed update aborts with its status" 3
assert_stderr_has "failed update message" "failed with exit 3"

run_entry DRY_RUN=1 RF_OMARCHY_USER="$login_user" RF_OMARCHY_UPDATE_COMMAND=preflight-update-stub
assert_status "dry-run succeeds" 0
assert_eq "dry-run runs nothing" "" "$(< "$calls")"

run_entry RF_SKIP_PREFLIGHT=true RF_OMARCHY_UPDATE_COMMAND=preflight-update-stub
assert_status "RF_SKIP_PREFLIGHT skips" 0
assert_eq "skip runs nothing" "" "$(< "$calls")"

run_entry RF_OMARCHY_PREFLIGHT_ENABLED=false RF_OMARCHY_UPDATE_COMMAND=preflight-update-stub
assert_status "a disabled preflight skips" 0
assert_eq "disabled runs nothing" "" "$(< "$calls")"

run_entry RF_SKIP_PREFLIGHT=maybe RF_OMARCHY_UPDATE_COMMAND=preflight-update-stub
assert_status "an invalid skip value aborts" 1
assert_eq "invalid skip runs nothing" "" "$(< "$calls")"

sandbox_data disabled-preflight omarchy-preflight.yaml > "$SANDBOX/disabled-preflight.dir" << 'EOF'
omarchy_preflight:
  enabled: false
  user: omarchy
  update_command: preflight-update-stub
  login_bin: sudo
  login_args: [-i, -u]
  omarchy_conf: /etc/omarchy.conf
EOF
disabled_preflight_dir="$(< "$SANDBOX/disabled-preflight.dir")"

run_entry -u RF_OMARCHY_PREFLIGHT_ENABLED HAKU_DATA_DIR="$disabled_preflight_dir"
assert_status "boolean enabled: false in omarchy-preflight.yaml skips" 0
assert_eq "boolean disabled preflight runs nothing" "" "$(< "$calls")"

sandbox_data custom-preflight omarchy-preflight.yaml > "$SANDBOX/custom-preflight.dir" << EOF
omarchy_preflight:
  enabled: true
  user: $login_user
  update_command: preflight-update-stub
  login_bin: $login_bin
  login_args: [-H, -u]
  omarchy_conf: /etc/omarchy.conf
EOF
custom_preflight_dir="$(< "$SANDBOX/custom-preflight.dir")"

run_entry \
  -u RF_OMARCHY_PREFLIGHT_ENABLED -u RF_OMARCHY_USER -u RF_OMARCHY_UPDATE_COMMAND -u RF_OMARCHY_LOGIN_BIN \
  HAKU_DATA_DIR="$custom_preflight_dir"
assert_status "custom omarchy-preflight.yaml runs through login command" 0
assert_eq "custom login_args from omarchy-preflight.yaml" "login -H -u $login_user preflight-update-stub" "$(< "$calls")"
