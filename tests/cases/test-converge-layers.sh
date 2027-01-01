#!/usr/bin/env bash
# Blocks C7-C12: opt-in orchestrators for workstation-converge layers 02-07.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

# shellcheck disable=SC2034 # read by assert_has
captured_stdout=""
# shellcheck disable=SC2034 # read by assert_stderr_has
captured_stderr=""
# shellcheck disable=SC2034 # read by assert_status
captured_status=0

stub_dir="$SANDBOX/stub-bin"
calls="$SANDBOX/converge-layers.calls"
sudo_calls="$SANDBOX/converge-layers-sudo.calls"
mkdir -p -- "$stub_dir"

cat > "$stub_dir/workstation-converge" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_CALLS"
if [[ " $* " == *" --check "* ]]; then
  if [[ -n ${STUB_STATE_FILE:-} ]]; then
    [[ -f $STUB_STATE_FILE ]] && exit 0
    exit 1
  fi
  exit "${STUB_CHECK_STATUS:-0}"
fi
if [[ -n ${STUB_STATE_FILE:-} ]]; then
  printf 'converged\n' > "$STUB_STATE_FILE"
fi
exit 0
EOF
cat > "$stub_dir/sudo" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_SUDO_CALLS"
exec "$@"
EOF
chmod +x "$stub_dir/workstation-converge" "$stub_dir/sudo"

stage() {
  rm -f -- "$calls" "$sudo_calls"
  touch -- "$calls" "$sudo_calls"
  with_runtime PATH="$stub_dir:$PATH" STUB_CALLS="$calls" STUB_SUDO_CALLS="$sudo_calls" \
    WORKSTATION_CONVERGE_BIN="$stub_dir/workstation-converge" "$@"
}

# 1. All configured layers check by default; explicit opt-out still works.
capture stage << 'EOF'
converge_all_layers
EOF
assert_status "default layers succeed" 0
assert_eq "each default layer checks once" 5 "$(count_lines "$calls")"
assert_has "layer 02 configures a wallpaper repository" "$(< "$calls")" "--wallpapers-repo https://github.com/robert-flo/wallpaper-collection.git"
assert_has "layer 04 scopes the global Clavis build without alexsh" "$(< "$calls")" "--only-user niri"
assert_has "sandbox boot reset is enabled with sandbox" "$(< "$calls")" "sandbox-btrfs-boot-reset.service"

capture stage << 'EOF'
CONVERGE_LAYER_02=false
CONVERGE_LAYER_03=false
CONVERGE_LAYER_04=false
CONVERGE_LAYER_05=false
CONVERGE_LAYER_07=false
converge_all_layers
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "disabled layers 02-07 succeed" 0
assert_changes "disabled layers 02-07 keep CHANGES at 0" 0
assert_eq "disabled layers 02-07 never call duo" 0 "$(count_lines "$calls")"

# 2. Layer 05 (Neovim dual) stateful Run 1 -> Run 2 (CHANGES=0)
l05_state="$SANDBOX/l05.converged"
capture stage STUB_STATE_FILE="$l05_state" << 'EOF'
CONVERGE_LAYER_05=true
CONVERGE_NVIMS_DIR=/z/nvims
CONVERGE_NVIMS_REPOS=(rvim=https://github.com/rf-2027/rvim.git)
converge_layer_05
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "layer 05 run 1 succeeds" 0
assert_changes "layer 05 run 1 counts 1 change" 1
assert_has "layer 05 passes --layer 05" "$(< "$calls")" "--layer 05 --non-interactive"
assert_has "layer 05 passes --nvims-dir" "$(< "$calls")" "--nvims-dir /z/nvims"
assert_has "layer 05 passes --nvims-repos" "$(< "$calls")" "--nvims-repos rvim=https://github.com/rf-2027/rvim.git"

capture stage STUB_STATE_FILE="$l05_state" << 'EOF'
CONVERGE_LAYER_05=true
CONVERGE_NVIMS_DIR=/z/nvims
CONVERGE_NVIMS_REPOS=(rvim=https://github.com/rf-2027/rvim.git)
converge_layer_05
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "layer 05 run 2 succeeds" 0
assert_changes "layer 05 run 2 keeps CHANGES at 0" 0
assert_eq "layer 05 run 2 only checks" 1 "$(count_lines "$calls")"

# 3. Layer 07 (timers) dry-run passes --timers and --obsolete-forkhub-confs without elevating
capture stage STUB_CHECK_STATUS=1 << 'EOF'
DRY_RUN=true
CONVERGE_LAYER_07=true
CONVERGE_TIMERS=(forkhub.timer)
CONVERGE_OBSOLETE_FORKHUB_CONFS=(wallpaper-clavis.conf)
converge_layer_07
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "layer 07 dry-run succeeds" 0
assert_changes "layer 07 dry-run counts 1 change" 1
assert_has "layer 07 passes --timers" "$(< "$calls")" "--timers forkhub.timer"
assert_has "layer 07 passes --obsolete-forkhub-confs" "$(< "$calls")" "--obsolete-forkhub-confs wallpaper-clavis.conf"
assert_eq "layer 07 dry-run does not elevate" 0 "$(count_lines "$sudo_calls")"

# 4. Layers 02/03/04 pass their exact layer id and abort on failing check
capture stage STUB_CHECK_STATUS=0 << 'EOF'
CONVERGE_LAYER_02=true
CONVERGE_LAYER_03=true
CONVERGE_LAYER_04=true
converge_layer_02
converge_layer_03
converge_layer_04
EOF
assert_status "layers 02/03/04 succeed when converged" 0
assert_eq "layers 02/03/04 each run check once" 3 "$(count_lines "$calls")"

capture stage STUB_CHECK_STATUS=6 << 'EOF'
CONVERGE_LAYER_03=true
converge_layer_03
EOF
assert_status "layer 03 failing check aborts with exit 6" 6

# 5. Chezmoi entry renders converge.yaml hash and guards CHEZMOI_SOURCE_DIR
entry="$HAKU_ROOT/dotfiles/.chezmoiscripts/02-stack/run_after_02-converge-layers.sh.tmpl"
rendered="$(chezmoi --source "$HAKU_ROOT" --config "$SANDBOX/no-chezmoi.toml" execute-template < "$entry")"
cfg_hash="$(sha256sum "$HAKU_ROOT/dotfiles/.chezmoidata/converge.yaml")"
assert_has "entry carries converge.yaml hash" "$rendered" "converge.yaml hash: ${cfg_hash%% *}"

capture env -u CHEZMOI_SOURCE_DIR bash "$entry" < /dev/null
assert_status "entry outside chezmoi exits 1" 1
