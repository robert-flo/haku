#!/usr/bin/env bash
# Opt-in google-dev-setup stage (hook 20-google-dev) and google-dev.yaml loader.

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
calls="$SANDBOX/google-dev.calls"
sudo_calls="$SANDBOX/google-dev-sudo.calls"
mkdir -p -- "$stub_dir"

cat > "$stub_dir/google-dev-setup" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_CALLS"
if [[ " $* " == *" --check "* ]]; then
  if [[ -n ${STUB_CHECK_EXIT:-} && $STUB_CHECK_EXIT != "0" ]]; then
    printf '[ERR] failed check\n'
    exit "$STUB_CHECK_EXIT"
  fi
  if [[ -n ${STUB_STATE_FILE:-} ]]; then
    if [[ -f $STUB_STATE_FILE ]]; then
      printf '[OK]   converged\n'
    else
      printf '[WARN] pending changes\n'
    fi
    exit 0
  fi
  if [[ ${STUB_HAS_WARN:-0} == "1" ]]; then
    printf '[WARN] pending changes\n'
  else
    printf '[OK]   converged\n'
  fi
  exit 0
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
chmod +x "$stub_dir/google-dev-setup" "$stub_dir/sudo"

stage() {
  rm -f -- "$calls" "$sudo_calls"
  touch -- "$calls" "$sudo_calls"
  with_runtime PATH="$stub_dir:$PATH" STUB_CALLS="$calls" STUB_SUDO_CALLS="$sudo_calls" \
    GOOGLE_DEV_BIN="$stub_dir/google-dev-setup" "$@"
}

# 1. Disabled by default -> no-op, CHANGES=0
capture stage << 'EOF'
converge_google_dev
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "disabled google-dev succeeds" 0
assert_changes "disabled google-dev keeps CHANGES at 0" 0
assert_eq "disabled google-dev never calls binary" 0 "$(count_lines "$calls")"

# 2. Stateful Run 1 -> Run 2 (CHANGES=0)
state_file="$SANDBOX/google-dev.converged"
capture stage STUB_STATE_FILE="$state_file" << 'EOF'
GOOGLE_DEV_ENABLED=true
converge_google_dev
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "google-dev run 1 succeeds" 0
assert_changes "google-dev run 1 counts 1 change" 1
assert_eq "google-dev run 1 checks then applies" 2 "$(count_lines "$calls")"
assert_has "google-dev passes --java" "$(< "$calls")" "--java java-21-openjdk"
assert_has "google-dev passes --sdk-root" "$(< "$calls")" "--sdk-root /opt/android-sdk"
assert_has "google-dev passes --components" "$(< "$calls")" "--components platform-tools,platforms;android-35,build-tools;35.0.0"
assert_has "google-dev passes --chrome-link" "$(< "$calls")" "--chrome-link /usr/local/bin/google-chrome"

capture stage STUB_STATE_FILE="$state_file" << 'EOF'
GOOGLE_DEV_ENABLED=true
converge_google_dev
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "google-dev run 2 succeeds" 0
assert_changes "google-dev run 2 keeps CHANGES at 0" 0
assert_eq "google-dev run 2 only checks" 1 "$(count_lines "$calls")"

# 3. Dry-run detects [WARN], counts change, does not elevate or apply
capture stage STUB_HAS_WARN=1 << 'EOF'
DRY_RUN=true
GOOGLE_DEV_ENABLED=true
converge_google_dev
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "google-dev dry-run succeeds" 0
assert_changes "google-dev dry-run counts 1 change" 1
assert_eq "google-dev dry-run only checks" 1 "$(count_lines "$calls")"
assert_eq "google-dev dry-run does not elevate" 0 "$(count_lines "$sudo_calls")"

# 4. Failing --check aborts with same exit code
capture stage STUB_CHECK_EXIT=5 << 'EOF'
GOOGLE_DEV_ENABLED=true
converge_google_dev
EOF
assert_status "google-dev failing check aborts" 5

# 5. Missing binary aborts fail-fast naming 00-duos
capture with_runtime GOOGLE_DEV_BIN="$SANDBOX/missing/google-dev-setup" << 'EOF'
GOOGLE_DEV_ENABLED=true
converge_google_dev
EOF
assert_status "missing google-dev-setup aborts" 1
assert_stderr_has "missing binary error names 00-duos" "00-duos"

# 6. Chezmoi entry renders google-dev.yaml hash and guards CHEZMOI_SOURCE_DIR
entry="$HAKU_ROOT/dotfiles/.chezmoiscripts/01-system/run_onchange_after_20-google-dev.sh.tmpl"
rendered="$(chezmoi --source "$HAKU_ROOT" --config "$SANDBOX/no-chezmoi.toml" execute-template < "$entry")"
cfg_hash="$(sha256sum "$HAKU_ROOT/dotfiles/.chezmoidata/google-dev.yaml")"
assert_has "entry carries google-dev.yaml hash" "$rendered" "google-dev.yaml hash: ${cfg_hash%% *}"

capture env -u CHEZMOI_SOURCE_DIR bash "$entry" < /dev/null
assert_status "entry outside chezmoi exits 1" 1
