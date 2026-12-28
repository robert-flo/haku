#!/usr/bin/env bash
# Omarchy theme state: haku seeds it for a user who never selected a theme,
# with omarchy-theme-set in headless mode and the icon links kept out of the
# user's data directory. A stub stands in for omarchy-theme-set.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

captured_stdout=""
# shellcheck disable=SC2034 # read by assert_stderr_has
captured_stderr=""
# shellcheck disable=SC2034 # read by assert_status
captured_status=0

line_count() {
  local count=""
  count="$(wc -l < "$1")"
  printf '%s\n' "$((count))"
}

stub_dir="$SANDBOX/theme-bin"
calls="$SANDBOX/theme.calls"
home="$SANDBOX/home"
current="$home/.local/state/omarchy/current"
mkdir -p -- "$stub_dir" "$home"
export home

# The stub logs its arguments, the headless flag and whether XDG_DATA_HOME is
# a directory outside the home, then writes the state unless STUB_THEME_WRITES
# is false.
cat > "$stub_dir/omarchy-theme-set" << 'EOF'
#!/usr/bin/env bash
data_outside=no
if [[ -d ${XDG_DATA_HOME:-} && $XDG_DATA_HOME != "$HOME"/* ]]; then
  data_outside=yes
fi
printf 'theme=%s headless=%s home=%s data_outside=%s\n' "$1" "${OMARCHY_THEME_HEADLESS:-}" "$HOME" "$data_outside" >> "$STUB_CALLS"
[[ ${STUB_THEME_STATUS:-0} == 0 ]] || exit "$STUB_THEME_STATUS"
[[ ${STUB_THEME_WRITES:-true} == true ]] || exit 0
mkdir -p -- "$HOME/.local/state/omarchy/current/theme"
printf '%s\n' "$1" > "$HOME/.local/state/omarchy/current/theme.name"
printf 'name: omarchy\n' > "$HOME/.local/state/omarchy/current/theme/hermes.yaml"
EOF
chmod +x "$stub_dir/omarchy-theme-set"

# The runtime resolves USER_HOME from passwd, not from HOME, so each scenario
# pins it to the sandbox home before it runs.
stage() {
  local scenario=""
  scenario="$(cat)"
  rm -rf -- "$current"
  rm -f -- "$calls"
  touch -- "$calls"
  # shellcheck disable=SC2016 # $home is expanded by the scenario, not here.
  printf 'USER_HOME="$home"\n%s\n' "$scenario" |
    with_runtime PATH="$stub_dir:$PATH" STUB_CALLS="$calls" HOME="$home" "$@"
}

capture stage << 'EOF'
seed_omarchy_theme
EOF
assert_status "a user without a theme gets one" 0
assert_eq "the theme is generated once" 1 "$(line_count "$calls")"
assert_has "the theme from runtime.json is generated headless" "$(< "$calls")" "theme=tokyo-night headless=1"
assert_has "the state lands in the invoking user's home" "$(< "$calls")" "home=$home"
assert_has "the icon links go to a scratch data directory" "$(< "$calls")" "data_outside=yes"
assert_exists "the Hermes skin exists afterwards" "$current/theme/hermes.yaml"
assert_eq "no scratch data directory is left behind" 0 "$(find "$TMPDIR" -mindepth 1 | wc -l)"

capture stage << 'EOF'
mkdir -p -- "$HOME/.local/state/omarchy/current/theme"
printf 'tokyo-night\n' > "$HOME/.local/state/omarchy/current/theme.name"
printf 'name: omarchy\n' > "$HOME/.local/state/omarchy/current/theme/hermes.yaml"
seed_omarchy_theme
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "a seeded theme succeeds" 0
assert_has "a seeded theme keeps CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "a seeded theme is left alone" 0 "$(line_count "$calls")"

capture stage << 'EOF'
mkdir -p -- "$HOME/.local/state/omarchy/current/theme"
printf 'catppuccin\n' > "$HOME/.local/state/omarchy/current/theme.name"
seed_omarchy_theme
EOF
assert_status "a selected theme without the skin is generated again" 0
assert_has "the selected theme is kept" "$(< "$calls")" "theme=catppuccin headless=1"

capture stage DRY_RUN=true << 'EOF'
DRY_RUN=true
seed_omarchy_theme
EOF
assert_status "a dry run without a theme succeeds" 0
assert_eq "a dry run does not generate the theme" 0 "$(line_count "$calls")"
assert_missing "a dry run writes no state" "$current"

capture stage STUB_THEME_STATUS=3 << 'EOF'
seed_omarchy_theme
EOF
assert_status "a failed theme generation aborts" 3

capture stage STUB_THEME_WRITES=false << 'EOF'
seed_omarchy_theme
EOF
assert_status "a generation that leaves no state aborts" 1
assert_stderr_has "the missing state is named" "no dejó theme.name y theme/hermes.yaml"

capture stage OMARCHY_THEME_SET_BIN=omarchy-theme-set-missing << 'EOF'
seed_omarchy_theme
EOF
assert_status "a missing omarchy-theme-set aborts" 1
assert_stderr_has "the missing command is named" "omarchy-theme-set-missing no está instalado"
