#!/usr/bin/env bash
# UNIQUE_USERS, user existence, wheel membership, and privileges.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

# capture and the assertions share these variables. Shellcheck does not follow
# the sourced helper, so declare them here.
captured_stdout=""
# shellcheck disable=SC2034 # read by assert_stderr_has
captured_stderr=""
# shellcheck disable=SC2034 # read by assert_status
captured_status=0

haku="$HAKU_ROOT/bin/haku"

capture with_runtime << 'EOF'
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/scripts/onboard.sh"
EXTRA_USERS=(niri "$INVOKING_USER" niri)
collect_unique_users
printf '%s\n' "${UNIQUE_USERS[@]}"
EOF
assert_status "duplicate users are removed" 0
capture with_runtime << 'EOF'
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/scripts/onboard.sh"
EXTRA_USERS=(zeta "$INVOKING_USER" alfa zeta)
collect_unique_users
printf '%s\n' "${UNIQUE_USERS[@]}"
EOF
assert_status "UNIQUE_USERS is collected" 0
sorted="$(printf '%s\n' "$captured_stdout" | sort -u)"
assert_eq "UNIQUE_USERS is sorted and unique" "$sorted" "$captured_stdout"
assert_has "UNIQUE_USERS includes the invoking user" "$captured_stdout" "$(id -un)"
assert_has "UNIQUE_USERS includes an extra user" "$captured_stdout" "zeta"

sandbox_data base-users workstation.yaml > "$SANDBOX/base-users.dir" << 'EOF'
workstation:
  role: padre
  bin: /usr/bin/workstation-converge
  admin_group: wheel
  users:
    - root
  disposable_users: []
  hardware: false
  amnesic: false
  sddm: false
  sudoers_dir: /etc/sudoers.d
EOF
base_users_dir="$(< "$SANDBOX/base-users.dir")"
capture with_runtime HAKU_DATA_DIR="$base_users_dir" << 'EOF'
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/scripts/onboard.sh"
collect_unique_users
printf '%s\n' "${UNIQUE_USERS[@]}"
EOF
assert_status "the base user list is read when --users is absent" 0
assert_has "the configured base user is included" "$captured_stdout" "root"

capture with_runtime HAKU_DATA_DIR="$base_users_dir" << 'EOF'
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/scripts/onboard.sh"
parse_args --users "niri"
collect_unique_users
printf '%s\n' "${UNIQUE_USERS[@]}"
EOF
assert_has "--users replaces the base list" "$captured_stdout" "niri"
if [[ $captured_stdout == *root* ]]; then
  fail "--users should not also add the base list"
fi
pass "--users does not add the base list"

capture "$haku" --padre --dry-run --users "haku-missing-user" < /dev/null
assert_status "a missing user exits 1" 1
assert_stderr_has "the missing user is reported" "no existe en el sistema"

nobody_groups="$(id -nG nobody)"
if grep -qxF wheel <<< "$(tr ' ' '\n' <<< "$nobody_groups")"; then
  skip "a padre user outside wheel is rejected" "nobody belongs to wheel"
else
  capture "$haku" --padre --dry-run --users nobody < /dev/null
  assert_status "a padre user outside wheel exits 1" 1
  assert_stderr_has "the missing wheel membership is reported" "debe pertenecer al grupo 'wheel'"
fi

capture "$haku" --hija --dry-run --users nobody < /dev/null
assert_status "hija does not require wheel" 0

admin_group="$(id -gn)"
sandbox_data admin-group workstation.yaml > "$SANDBOX/admin-group.dir" << EOF
workstation:
  role: padre
  bin: /usr/bin/workstation-converge
  admin_group: ${admin_group}
  users: []
  disposable_users: []
  hardware: false
  amnesic: false
  sddm: false
  sudoers_dir: /etc/sudoers.d
EOF
admin_group_dir="$(< "$SANDBOX/admin-group.dir")"

if ((EUID == 0)); then
  skip "missing privileges abort outside dry-run" "the test is running as root"
else
  capture env HAKU_DATA_DIR="$admin_group_dir" "$haku" --padre < /dev/null
  assert_status "a non-root run without dry-run exits 1" 1
  assert_stderr_has "the privilege check asks for sudo" "privilegios administrativos"
fi

capture env HAKU_DATA_DIR="$admin_group_dir" "$haku" --padre --dry-run < /dev/null
assert_status "dry-run does not require root" 0
