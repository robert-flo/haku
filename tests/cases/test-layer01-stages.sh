#!/usr/bin/env bash
# Stages 1.5-1.7 (C3 hardware, C5 amnesic, C6 sddm): haku orchestrates the
# surgical flags of workstation-converge (0.2.0-5+) based on workstation.yaml.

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
calls="$SANDBOX/layer01.calls"
sudo_calls="$SANDBOX/layer01-sudo.calls"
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

# 1. Default install runs all three checks. Disabling them makes them no-ops.
capture stage << 'EOF'
converge_hardware
converge_amnesic
converge_sddm
EOF
assert_status "default Layer 01 stages succeed" 0
assert_eq "default Layer 01 stages each check once" 3 "$(count_lines "$calls")"

capture stage << 'EOF'
WORKSTATION_HARDWARE_ENABLED=false
WORKSTATION_AMNESIC_ENABLED=false
WORKSTATION_SDDM_ENABLED=false
converge_hardware
converge_amnesic
converge_sddm
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "disabled Layer 01 stages succeed" 0
assert_changes "disabled Layer 01 stages keep CHANGES at 0" 0
assert_eq "disabled Layer 01 stages never call duo" 0 "$(count_lines "$calls")"

# 2. Amnesic enabled with empty disposable_users is a clean no-op
capture stage << 'EOF'
WORKSTATION_AMNESIC_ENABLED=true
DISPOSABLE_USERS=()
converge_amnesic
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "amnesic without disposable users succeeds" 0
assert_changes "amnesic without disposable users keeps CHANGES at 0" 0
assert_eq "amnesic without disposable users skips duo" 0 "$(count_lines "$calls")"

# 3. Hardware stateful Run 1 (apply) -> Run 2 (CHANGES=0)
hw_state="$SANDBOX/hw.converged"
capture stage STUB_STATE_FILE="$hw_state" << 'EOF'
WORKSTATION_HARDWARE_ENABLED=true
converge_hardware
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "hardware run 1 succeeds" 0
assert_changes "hardware run 1 counts 1 change" 1
assert_has "hardware run 1 uses --hardware-only" "$(< "$calls")" "--hardware-only --non-interactive"

capture stage STUB_STATE_FILE="$hw_state" << 'EOF'
WORKSTATION_HARDWARE_ENABLED=true
converge_hardware
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "hardware run 2 succeeds" 0
assert_changes "hardware run 2 keeps CHANGES at 0" 0
assert_eq "hardware run 2 only checks" 1 "$(count_lines "$calls")"

# 4. Amnesic dry-run passes --disposable-users without elevating or applying
capture stage STUB_CHECK_STATUS=1 << 'EOF'
DRY_RUN=true
WORKSTATION_AMNESIC_ENABLED=true
DISPOSABLE_USERS=(guest sandbox)
converge_amnesic
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "amnesic dry-run succeeds" 0
assert_changes "amnesic dry-run counts 1 change" 1
assert_has "amnesic passes --amnesic-only" "$(< "$calls")" "--amnesic-only --non-interactive"
assert_has "amnesic passes --disposable-users" "$(< "$calls")" "--disposable-users guest sandbox"
assert_eq "amnesic dry-run does not elevate" 0 "$(count_lines "$sudo_calls")"

# 5. SDDM passes optional HAKU_SDDM_WALLPAPER and aborts on failing check
capture stage STUB_CHECK_STATUS=5 << 'EOF'
WORKSTATION_SDDM_ENABLED=true
HAKU_SDDM_WALLPAPER=/tmp/wall.jpg
converge_sddm
EOF
assert_status "sddm failing check aborts with exit 5" 5
assert_has "sddm passes --sddm-only" "$(< "$calls")" "--sddm-only --non-interactive"
assert_has "sddm passes --sddm-wallpaper" "$(< "$calls")" "--sddm-wallpaper /tmp/wall.jpg"

# 6. Chezmoi entries render workstation.yaml hash and guard CHEZMOI_SOURCE_DIR
settings_hash="$(sha256sum "$HAKU_ROOT/dotfiles/.chezmoidata/workstation.yaml")"
for entry_name in \
  "01-system/run_before_05-hardware.sh.tmpl" \
  "01-system/run_before_06-amnesic.sh.tmpl" \
  "01-system/run_before_07-sddm.sh.tmpl"; do
  entry="$HAKU_ROOT/dotfiles/.chezmoiscripts/$entry_name"
  rendered="$(chezmoi --source "$HAKU_ROOT" --config "$SANDBOX/no-chezmoi.toml" execute-template < "$entry")"
  assert_has "$entry_name carries workstation.yaml hash" "$rendered" "workstation.yaml hash: ${settings_hash%% *}"
  capture env -u CHEZMOI_SOURCE_DIR bash "$entry" < /dev/null
  assert_status "$entry_name outside chezmoi exits 1" 1
done
