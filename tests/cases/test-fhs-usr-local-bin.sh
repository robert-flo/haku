#!/usr/bin/env bash
# Ola 1 (#64): FHS guard — desktop flavors and absorbed utilities must live
# under /usr (packaged in [haku-arch]), never in /usr/local/bin/.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

forbidden_bins=(
  niri
  niri-session
  key
  key-sysmon
  clavis-fish-theme
  nyxuri
  nyxuri-shell
  brief-table
  rf-night-shutdown
  seed-vscode-config
)

local_bin_dir="${FHS_GUARD_LOCAL_BIN:-/usr/local/bin}"

if [[ -d $local_bin_dir ]]; then
  for bin in "${forbidden_bins[@]}"; do
    if [[ -e "$local_bin_dir/$bin" || -L "$local_bin_dir/$bin" ]]; then
      fail "FHS violation: custom binary '$bin' found in $local_bin_dir (must be packaged under /usr)"
    fi
  done
  pass "no forbidden flavor/utility binaries in $local_bin_dir"
else
  pass "$local_bin_dir does not exist (clean FHS)"
fi

# Static guard: runtime scripts must not install desktop flavors into /usr/local/bin
if grep -REn '/usr/local/bin/(niri|key|clavis-fish-theme|nyxuri)' "$HAKU_ROOT/runtime/" > /dev/null 2>&1; then
  fail "runtime/ contains /usr/local/bin/ install path for desktop flavors"
fi
pass "runtime/ contains no /usr/local/bin/ paths for desktop flavors"

# Static guard: dotfiles/ must not reference retired /opt/src/ desktop flavor clones
if grep -REn '/opt/src/(niri-edge|key-cli|clavis-fish-theme|nyxuri)' "$HAKU_ROOT/dotfiles/" > /dev/null 2>&1; then
  fail "dotfiles/ contains retired /opt/src/ path for desktop flavors"
fi
pass "dotfiles/ contains no /opt/src/ paths for desktop flavors"
