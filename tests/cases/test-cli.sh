#!/usr/bin/env bash
# Command flags, help, and argument errors.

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

capture "$haku" --help < /dev/null
assert_status "--help exits successfully" 0
assert_has "--help names haku" "$captured_stdout" "sudo haku [OPCIONES]"
assert_has "--help documents --full" "$captured_stdout" "--full"
assert_has "--help prints ZROOT from the loaded settings" "$captured_stdout" "default: /z"
assert_has "--help prints the workspace from the loaded settings" "$captured_stdout" "/z/pj-omarchy"

capture "$haku" -h < /dev/null
assert_status "-h exits successfully" 0

capture with_runtime ZROOT=/sandbox/z << 'EOF'
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/scripts/onboard.sh"
show_help
EOF
assert_status "help follows an overridden ZROOT" 0
assert_has "help prints the overridden workspace" "$captured_stdout" "/sandbox/z/pj-omarchy"

capture "$haku" --unknown < /dev/null
assert_status "an unknown flag exits 1" 1
assert_stderr_has "an unknown flag is reported" "Opción desconocida: --unknown"
assert_has "an unknown flag also prints help" "$captured_stdout" "sudo haku [OPCIONES]"

capture "$haku" --users < /dev/null
assert_status "--users without a value exits 2" 2
assert_stderr_has "the missing --users value is reported" "La opción --users requiere"

capture "$haku" --users "" --padre --dry-run < /dev/null
assert_status "--users with an empty value exits 2" 2

capture "$haku" --users --padre --dry-run < /dev/null
assert_status "--users followed by a flag exits 2" 2

capture "$haku" --only-user < /dev/null
assert_status "--only-user without a value exits 2" 2
assert_stderr_has "the missing --only-user value is reported" "La opción --only-user requiere"

capture "$haku" --only-user --padre --dry-run < /dev/null
assert_status "--only-user followed by a flag exits 2" 2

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

for flag in --padre --dev --hija --client --hijas; do
  capture env HAKU_DATA_DIR="$admin_group_dir" \
    "$haku" "$flag" --dry-run --skip-fork-sync --full --only-user niri < /dev/null
  assert_status "$flag with the other accepted flags succeeds in dry-run" 0
done

# Running bin/haku --padre --dry-run twice produces identical output and no mutations.
cli_stub_dir="$SANDBOX/cli-stubs"
cli_state_dir="$SANDBOX/cli-packaging-state"
mkdir -p -- "$cli_stub_dir" "$cli_state_dir"
cat > "$cli_stub_dir/git" << 'EOF'
#!/usr/bin/env bash
if [[ ${1:-} == "ls-remote" ]]; then
  printf 'aaaa1111bbbb2222cccc3333dddd4444eeee5555\t%s\n' "${@: -1}"
  exit 0
fi
exit 0
EOF
chmod +x "$cli_stub_dir/git"
cli_state_before="$(find "$cli_state_dir" -mindepth 1 | sort)"
assert_identical_runs "bin/haku --padre --dry-run is deterministic across two runs" \
  env PATH="$cli_stub_dir:$PATH" \
  PACKAGING_STATE_DIR="$cli_state_dir" \
  HAKU_DATA_DIR="$admin_group_dir" \
  "$haku" --padre --dry-run --skip-fork-sync --only-user niri
assert_eq "bin/haku --padre --dry-run leaves packaging state untouched" "$cli_state_before" \
  "$(find "$cli_state_dir" -mindepth 1 | sort)"

capture with_runtime << 'EOF'
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/scripts/onboard.sh"
parse_args --dev --dry-run --full --skip-fork-sync --only-user niri --users "niri niri"
printf '%s\n' "$ROLE" "$DRY_RUN" "$FULL_CONVERGENCE" "$SKIP_FORK_SYNC" "$ONLY_USER" "${EXTRA_USERS[*]}"
EOF
assert_status "valid flags are stored" 0
assert_stdout "valid flags set the run state" $'padre\ntrue\ntrue\ntrue\nniri\nniri niri'

capture with_runtime << 'EOF'
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/scripts/onboard.sh"
parse_args --client --only-user niri
printf '%s\n' "$ROLE" "$ONLY_USER" "${#UNIQUE_USERS[@]}"
EOF
assert_stdout "--only-user is stored and does not build UNIQUE_USERS" $'hija\nniri\n0'
