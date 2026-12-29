#!/usr/bin/env bash
# Stage 0.3: pre-install fork audit and upstream sync via the forkhub duo.
# Stubs stand in for forkhub, gh, and sudo so the case never touches GitHub
# credentials or real repositories.

set -Eeuo pipefail
unset HAKU_SKIP_FORK_SYNC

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

line_count() {
  local file="$1"
  local count=""

  if [[ ! -f $file ]]; then
    printf '0\n'
    return 0
  fi
  count="$(wc -l < "$file")"
  printf '%s\n' "$((count))"
}

assert_not_has() {
  local label="$1"
  local haystack="$2"
  local needle="$3"
  if [[ $haystack == *"$needle"* ]]; then
    fail "$label: [$needle] unexpectedly found in [$haystack]"
  fi
  pass "$label"
}

stub_dir="$SANDBOX/forkhub-stubs"
calls_dir="$SANDBOX/forkhub-calls"
state_file="$SANDBOX/forkhub-behind.state"
mkdir -p -- "$stub_dir" "$calls_dir"

forkhub_calls="$calls_dir/forkhub.calls"
gh_calls="$calls_dir/gh.calls"
sudo_calls="$calls_dir/sudo.calls"

cat > "$stub_dir/forkhub" << 'EOF'
#!/usr/bin/env bash
printf '%s|%s|%s\n' "${FORKHUB_CONF_DIR:-}" "${HOME:-}" "$*" >> "$STUB_FORKHUB_CALLS"

if [[ -n ${STUB_NO_SUMMARY:-} ]]; then
  printf 'salida sin linea estructurada\n'
  exit "${STUB_SYNC_RC:-0}"
fi

behind=0
if [[ -n ${STUB_STATE_FILE:-} && -f $STUB_STATE_FILE ]]; then
  behind="$(< "$STUB_STATE_FILE")"
fi

failed="${STUB_FAILED:-0}"
synced=0
is_check=false
for arg in "$@"; do
  if [[ $arg == "--check" ]]; then
    is_check=true
  fi
done

if [[ $is_check == "false" && $failed == "0" && -z ${STUB_SYNC_RC:-} ]]; then
  synced="$behind"
  if [[ -n ${STUB_STATE_FILE:-} ]]; then
    printf '0\n' > "$STUB_STATE_FILE"
  fi
fi

printf 'synced=%s failed=%s behind=%s\n' "$synced" "$failed" "$behind"
if [[ -n ${STUB_SYNC_RC:-} ]]; then
  exit "$STUB_SYNC_RC"
fi
if ((failed > 0 && ${STUB_FORCE_RC0:-0} == 0)); then
  exit 1
fi
exit 0
EOF

cat > "$stub_dir/gh" << 'EOF'
#!/usr/bin/env bash
printf '%s|%s\n' "${FORKHUB_CONF_DIR:-}" "$*" >> "$STUB_GH_CALLS"
if [[ ${1:-} == "auth" && ${2:-} == "status" && -n ${STUB_GH_UNAUTH:-} ]]; then
  exit 1
fi
exit 0
EOF

cat > "$stub_dir/sudo" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_SUDO_CALLS"
if [[ ${1:-} == "-u" ]]; then
  shift 2
fi
exec "$@"
EOF

chmod +x "$stub_dir"/*

sandbox_data custom-forkhub forkhub.yaml > "$SANDBOX/custom-forkhub.dir" << EOF
forkhub:
  bin: ${stub_dir}/forkhub
  repos_dir: ${SANDBOX}/fleet/repos.d
  sync_args:
    - sync-upstream
    - --all
  check_flag: --check
EOF
custom_forkhub_dir="$(< "$SANDBOX/custom-forkhub.dir")"

stage() {
  rm -f -- "$forkhub_calls" "$gh_calls" "$sudo_calls"
  touch -- "$forkhub_calls" "$gh_calls" "$sudo_calls"
  with_runtime \
    -u FORKHUB_BIN \
    -u FORKHUB_CONF_DIR \
    -u HAKU_SKIP_FORK_SYNC \
    HAKU_DATA_DIR="$custom_forkhub_dir" \
    BOOTSTRAP_GH_BIN="$stub_dir/gh" \
    STUB_FORKHUB_CALLS="$forkhub_calls" \
    STUB_GH_CALLS="$gh_calls" \
    STUB_SUDO_CALLS="$sudo_calls" \
    STUB_STATE_FILE="$state_file" \
    "$@"
}

# 1. --skip-fork-sync skips without calling gh or forkhub
printf '0\n' > "$state_file"
capture stage SKIP_FORK_SYNC=true << 'EOF'
sync_forkhub_upstream
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "--skip-fork-sync succeeds" 0
assert_has "--skip-fork-sync logs omission" "$captured_stdout" "Omitiendo auditoría y sincronización previa de forks (--skip-fork-sync / HAKU_SKIP_FORK_SYNC)."
assert_has "--skip-fork-sync leaves CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "--skip-fork-sync does not call gh" 0 "$(line_count "$gh_calls")"
assert_eq "--skip-fork-sync does not call forkhub" 0 "$(line_count "$forkhub_calls")"

# 2. DRY_RUN with missing FORKHUB_BIN warns/records pending change without aborting
capture stage FORKHUB_BIN="$SANDBOX/missing-forkhub" << 'EOF'
DRY_RUN=true
sync_forkhub_upstream
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "dry-run missing forkhub does not abort" 0
assert_has "dry-run missing forkhub reports pending change" "$captured_stdout" "Falta forkhub en ${SANDBOX}/missing-forkhub"
assert_has "dry-run missing forkhub bumps CHANGES" "$captured_stdout" "CHANGES=1"
assert_eq "dry-run missing forkhub does not call forkhub" 0 "$(line_count "$forkhub_calls")"

# 3. DRY_RUN with missing gh warns/records pending change without aborting
capture stage BOOTSTRAP_GH_BIN="$SANDBOX/missing-gh" << 'EOF'
DRY_RUN=true
sync_forkhub_upstream
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "dry-run missing gh does not abort" 0
assert_has "dry-run missing gh reports pending change" "$captured_stdout" "Falta GitHub CLI (${SANDBOX}/missing-gh)"
assert_has "dry-run missing gh bumps CHANGES" "$captured_stdout" "CHANGES=1"
assert_eq "dry-run missing gh does not call forkhub" 0 "$(line_count "$forkhub_calls")"

# 4. DRY_RUN with tools present runs read-only --check once and reports behind count
printf '2\n' > "$state_file"
capture stage << 'EOF'
DRY_RUN=true
sync_forkhub_upstream
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "dry-run check succeeds" 0
assert_has "dry-run check reports behind forks" "$captured_stdout" "Hay 2 fork(s) detrás de upstream"
assert_has "dry-run check keeps state untouched" "$(< "$state_file")" "2"
assert_has "dry-run check leaves CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "dry-run check calls forkhub once" 1 "$(line_count "$forkhub_calls")"
assert_has "dry-run check passes --check" "$(< "$forkhub_calls")" "|sync-upstream --all --check"
assert_eq "dry-run check does not call gh" 0 "$(line_count "$gh_calls")"

# 5. DRY_RUN with behind=0 reports fleet up to date
printf '0\n' > "$state_file"
capture stage << 'EOF'
DRY_RUN=true
sync_forkhub_upstream
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "dry-run up-to-date succeeds" 0
assert_has "dry-run up-to-date logs ok" "$captured_stdout" "[✓] [DRY-RUN] la flota de forks está al día con upstream (behind=0)."
assert_has "dry-run up-to-date leaves CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "dry-run up-to-date calls forkhub once" 1 "$(line_count "$forkhub_calls")"

# 6. Missing FORKHUB_BIN aborts fail-fast outside dry-run
capture stage FORKHUB_BIN="$SANDBOX/missing-forkhub" << 'EOF'
sync_forkhub_upstream
EOF
assert_status "missing forkhub binary aborts" 1
assert_stderr_has "missing forkhub reports path" "$SANDBOX/missing-forkhub"
assert_stderr_has "missing forkhub references stage 00-duos" "00-duos"
assert_eq "missing forkhub does not call gh" 0 "$(line_count "$gh_calls")"

# 7. Missing gh binary aborts fail-fast outside dry-run
capture stage BOOTSTRAP_GH_BIN="$SANDBOX/missing-gh" << 'EOF'
sync_forkhub_upstream
EOF
assert_status "missing gh binary aborts" 1
assert_stderr_has "missing gh reports binary" "$SANDBOX/missing-gh"
assert_stderr_has "missing gh references stage 0.2a" "0.2a"
assert_eq "missing gh does not call forkhub" 0 "$(line_count "$forkhub_calls")"

# 8. Unauthenticated gh aborts fail-fast without calling forkhub
capture stage STUB_GH_UNAUTH=1 << 'EOF'
sync_forkhub_upstream
EOF
assert_status "unauthenticated gh aborts" 1
assert_stderr_has "unauthenticated gh reports error" "GitHub CLI no autenticado"
assert_eq "unauthenticated gh calls gh auth status once" 1 "$(line_count "$gh_calls")"
assert_eq "unauthenticated gh does not call forkhub" 0 "$(line_count "$forkhub_calls")"

# 9. Stateful two-run idempotency test: run 1 syncs 1 repo (CHANGES=1), run 2 is converged (CHANGES=0)
printf '1\n' > "$state_file"
capture stage << 'EOF'
sync_forkhub_upstream
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "run 1 succeeds" 0
assert_has "run 1 logs completion" "$captured_stdout" "ya la flota de forks fue verificada y sincronizada contra upstream."
assert_has "run 1 reports CHANGES=1 for synced repo" "$captured_stdout" "CHANGES=1"
assert_eq "run 1 calls forkhub once" 1 "$(line_count "$forkhub_calls")"
assert_has "run 1 receives configured FORKHUB_CONF_DIR" "$(< "$forkhub_calls")" "${SANDBOX}/fleet/repos.d|"
assert_has "run 1 runs sync-upstream --all" "$(< "$forkhub_calls")" "|sync-upstream --all"
assert_eq "run 1 clears state to 0" "0" "$(< "$state_file")"

capture stage << 'EOF'
sync_forkhub_upstream
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "run 2 succeeds" 0
assert_has "run 2 logs completion" "$captured_stdout" "ya la flota de forks fue verificada y sincronizada contra upstream."
assert_has "run 2 reports synced=0" "$captured_stdout" "synced=0 failed=0 behind=0"
assert_has "run 2 reports CHANGES=0" "$captured_stdout" "CHANGES=0"
assert_eq "run 2 calls forkhub once" 1 "$(line_count "$forkhub_calls")"
assert_eq "run 2 keeps state at 0" "0" "$(< "$state_file")"

# 10. FORKHUB_CONF_DIR env override propagates to forkhub
capture stage FORKHUB_CONF_DIR="$SANDBOX/override/repos.d" << 'EOF'
sync_forkhub_upstream
EOF
assert_status "FORKHUB_CONF_DIR override succeeds" 0
assert_has "override reaches forkhub" "$(< "$forkhub_calls")" "${SANDBOX}/override/repos.d|"

# 11. Under root, as_invoker_forkhub drops to INVOKING_USER with HOME and FORKHUB_CONF_DIR
capture stage PATH="$stub_dir:$PATH" << 'EOF'
is_root() { return 0; }
INVOKING_USER="tester"
USER_HOME="/tmp/tester-home"
sync_forkhub_upstream
EOF
assert_status "root drop to invoking user succeeds" 0
assert_eq "sudo is invoked for gh and single forkhub call" 2 "$(line_count "$sudo_calls")"
assert_has "sudo runs sync-upstream --all with FORKHUB_CONF_DIR" "$(< "$sudo_calls")" "-u tester env HOME=/tmp/tester-home FORKHUB_CONF_DIR=${SANDBOX}/fleet/repos.d ${stub_dir}/forkhub sync-upstream --all"

# 12. Non-zero exit from forkhub logs WARN with exit code and never prints [✓]
capture stage STUB_SYNC_RC=3 << 'EOF'
sync_forkhub_upstream
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "failing forkhub sync-upstream is non-fatal" 0
assert_stderr_has "failing sync-upstream logs WARN tag" "[WARN]"
assert_stderr_has "failing sync-upstream names command and exit code" "forkhub sync-upstream --all devolvió exit 3"
assert_stderr_has "failing sync-upstream logs summary warning" "terminó con advertencias"
assert_not_has "failing sync-upstream never prints ok mark" "$captured_stdout" "[✓]"
assert_eq "failing sync-upstream calls forkhub once" 1 "$(line_count "$forkhub_calls")"

# 13. Exit 0 with failed>0 still logs WARN and never prints [✓]
capture stage STUB_FAILED=1 STUB_FORCE_RC0=1 << 'EOF'
sync_forkhub_upstream
EOF
assert_status "failed>0 with rc 0 is non-fatal" 0
assert_stderr_has "failed>0 logs WARN tag" "[WARN]"
assert_stderr_has "failed>0 reports counts" "synced=0 failed=1 behind=0"
assert_not_has "failed>0 never prints ok mark" "$captured_stdout" "[✓]"

# 14. Missing structured summary logs WARN and never prints [✓]
capture stage STUB_NO_SUMMARY=1 << 'EOF'
sync_forkhub_upstream
EOF
assert_status "missing summary is non-fatal" 0
assert_stderr_has "missing summary logs WARN tag" "[WARN]"
assert_stderr_has "missing summary mentions missing summary" "sin resumen estructurado"
assert_not_has "missing summary never prints ok mark" "$captured_stdout" "[✓]"

# 15. Chezmoi entry renders hash of forkhub.yaml and runs from a temporary copy
entry="$HAKU_ROOT/dotfiles/.chezmoiscripts/00-auth/run_onchange_before_03-forkhub.sh.tmpl"
rendered="$SANDBOX/rendered-03-forkhub.sh"
expected_hash="$(sha256sum "$HAKU_ROOT/dotfiles/.chezmoidata/forkhub.yaml" | awk '{print $1}')"
chezmoi --source "$HAKU_ROOT/dotfiles" --config "$SANDBOX/no-chezmoi.toml" \
  execute-template < "$entry" > "$rendered"
assert_has "rendered entry embeds forkhub.yaml sha256" "$(< "$rendered")" "$expected_hash"

rm -f -- "$forkhub_calls" "$gh_calls"
touch -- "$forkhub_calls" "$gh_calls"
capture env \
  -u FORKHUB_BIN \
  -u FORKHUB_CONF_DIR \
  CHEZMOI_SOURCE_DIR="$HAKU_ROOT/dotfiles" \
  HAKU_DATA_DIR="$custom_forkhub_dir" \
  BOOTSTRAP_GH_BIN="$stub_dir/gh" \
  STUB_FORKHUB_CALLS="$forkhub_calls" \
  STUB_GH_CALLS="$gh_calls" \
  bash "$rendered" < /dev/null
assert_status "chezmoi entry runs from a temporary copy via CHEZMOI_SOURCE_DIR" 0
assert_eq "chezmoi entry invokes forkhub once" 1 "$(line_count "$forkhub_calls")"

capture env -u CHEZMOI_SOURCE_DIR bash "$rendered"
assert_status "chezmoi entry fails without CHEZMOI_SOURCE_DIR" 1
assert_stderr_has "missing CHEZMOI_SOURCE_DIR is reported" "CHEZMOI_SOURCE_DIR"
