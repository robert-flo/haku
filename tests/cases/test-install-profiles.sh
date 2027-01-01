#!/usr/bin/env bash
set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

# shellcheck disable=SC2034 # used by assertions
captured_stdout="" captured_stderr="" captured_status=0

capture with_runtime << 'EOF'
printf 'base=%s\ndisposable=%s\nlinger=%s\ndisabled=%s\n' \
  "${BASE_USERS[*]}" "${DISPOSABLE_USERS[*]}" "${LINGER_USERS[*]}" "${DISABLED_USERS[*]}"
printf 'enabled=%s\n' "$(packs_list_enabled_users | paste -sd ' ')"
EOF
assert_status "default profile selection succeeds" 0
assert_stdout "system provisioning and packs use the same enabled matrix" \
  $'base=niri niri-classic omarchy\ndisposable=guest hypr-upstream niri-upstream sandbox\nlinger=niri\ndisabled=alexsh nyxuri nyxuri-upstream\nenabled=guest hypr-upstream niri niri-classic niri-upstream omarchy sandbox'

stub_dir="$SANDBOX/install-bin"
mkdir -p -- "$stub_dir" "$SANDBOX/home"
cat > "$stub_dir/chezmoi" << 'EOF'
#!/usr/bin/env bash
printf 'system role=%s %s\n' "$HAKU_ROLE" "$*"
[[ " $* " == *" --dry-run "* ]]
EOF
cat > "$stub_dir/workstation-converge" << 'EOF'
#!/usr/bin/env bash
printf 'duo %s\n' "$*"
[[ " $* " == *" --check "* ]]
EOF
cat > "$stub_dir/getent" << 'EOF'
#!/usr/bin/env bash
if [[ $* == "-s files passwd nyxuri" ]]; then
  printf 'nyxuri:x:2000:2000::/home/nyxuri:/bin/bash\n'
elif [[ ${1:-} == "-s" ]]; then
  exit 2
else
  exec /usr/bin/getent "$@"
fi
EOF
cat > "$stub_dir/du" << 'EOF'
#!/usr/bin/env bash
[[ ${!#} == "/home/nyxuri" ]] || exit 9
printf '12M\t/home/nyxuri\n'
EOF
chmod +x "$stub_dir"/*

preview() {
  local role="$1"
  shift
  env HOME="$SANDBOX/home" PATH="$stub_dir:$PATH" \
    CHEZMOI_EXECUTABLE="$(command -v chezmoi)" \
    WORKSTATION_CONVERGE_BIN="$stub_dir/workstation-converge" \
    RF_SKIP_PREFLIGHT=true "$@" \
    make -s -C "$HAKU_ROOT" "install-$role" CHEZMOI_BIN="$stub_dir/chezmoi" DRY_RUN=1
}

for role in padre hija; do
  capture preview "$role"
  assert_status "$role dry-run succeeds without the target accounts" 0
  assert_has "$role dry-run previews Plane 1" "$captured_stdout" "system role=$role --source"
  assert_has "$role dry-run previews every enabled profile" "$captured_stdout" \
    "Perfiles habilitados (simulación): guest hypr-upstream niri niri-classic niri-upstream omarchy sandbox"
  assert_has "$role dry-run reports disabled account disk drift" "$captured_stderr" "nyxuri (/home/nyxuri, 12M)"
  [[ $captured_stdout != *"--alexsh-only"* ]] || fail "disabled alexsh unexpectedly converged"
  assert_missing "$role dry-run never creates installer state" "$SANDBOX/home/.config"
  first="$captured_stdout"
  capture preview "$role"
  assert_status "$role repeated dry-run succeeds" 0
  assert_stdout "$role repeated dry-run is deterministic" "$first"
done

data_dir="$(sed '/^    alexsh:$/ { n; s/enabled: false/enabled: true/; }' \
  "$HAKU_ROOT/dotfiles/.chezmoidata/profiles.yaml" | sandbox_data active-alexsh profiles.yaml)"
capture preview padre HAKU_DATA_DIR="$data_dir"
assert_status "newly enabled alexsh can be previewed" 0
assert_has "alexsh delegates check-only drift detection to the duo" "$captured_stdout" "duo --alexsh-only --non-interactive"
assert_has "alexsh scopes the duo to the selected profile" "$captured_stdout" "--only-user alexsh --check"
assert_eq "alexsh duo only invoked once in dry-run" 1 "$(grep -c '^duo ' <<< "$captured_stdout")"
