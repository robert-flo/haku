#!/usr/bin/env bash
# Stage 0.3: pre-install fork audit and upstream sync via the forkhub duo.
# Stubs stand in for forkhub, gh, and sudo so the case never touches GitHub
# credentials or real repositories.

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

stub_dir="$SANDBOX/forkhub-stubs"
calls_dir="$SANDBOX/forkhub-calls"
mkdir -p -- "$stub_dir" "$calls_dir"

forkhub_calls="$calls_dir/forkhub.calls"
gh_calls="$calls_dir/gh.calls"
sudo_calls="$calls_dir/sudo.calls"

cat > "$stub_dir/forkhub" << 'EOF'
#!/usr/bin/env bash
printf '%s|%s|%s\n' "${FORKHUB_CONF_DIR:-}" "${HOME:-}" "$*" >> "$STUB_FORKHUB_CALLS"
if [[ ${1:-} == "upstream" && -n ${STUB_UPSTREAM_RC:-} ]]; then
  exit "$STUB_UPSTREAM_RC"
fi
if [[ ${1:-} == "sync-upstream" && -n ${STUB_SYNC_RC:-} ]]; then
  exit "$STUB_SYNC_RC"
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
EOF
custom_forkhub_dir="$(< "$SANDBOX/custom-forkhub.dir")"

stage() {
  rm -f -- "$forkhub_calls" "$gh_calls" "$sudo_calls"
  touch -- "$forkhub_calls" "$gh_calls" "$sudo_calls"
  with_runtime \
    -u FORKHUB_BIN \
    -u FORKHUB_CONF_DIR \
    HAKU_DATA_DIR="$custom_forkhub_dir" \
    BOOTSTRAP_GH_BIN="$stub_dir/gh" \
    STUB_FORKHUB_CALLS="$forkhub_calls" \
    STUB_GH_CALLS="$gh_calls" \
    STUB_SUDO_CALLS="$sudo_calls" \
    "$@"
}

# 1. --skip-fork-sync skips without calling gh or forkhub
capture stage SKIP_FORK_SYNC=true << 'EOF'
sync_forkhub_upstream
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "--skip-fork-sync succeeds" 0
assert_has "--skip-fork-sync logs omission" "$captured_stdout" "Omitiendo auditoría y sincronización previa de forks (--skip-fork-sync)."
assert_has "--skip-fork-sync leaves CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "--skip-fork-sync does not call gh" 0 "$(line_count "$gh_calls")"
assert_eq "--skip-fork-sync does not call forkhub" 0 "$(line_count "$forkhub_calls")"

# 2. DRY_RUN skips without calling gh or forkhub
capture stage << 'EOF'
DRY_RUN=true
sync_forkhub_upstream
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "dry-run succeeds" 0
assert_has "dry-run logs planned forkhub commands" "$captured_stdout" "[DRY-RUN] Se auditarían y sincronizarían los forks contra upstream"
assert_has "dry-run leaves CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "dry-run does not call gh" 0 "$(line_count "$gh_calls")"
assert_eq "dry-run does not call forkhub" 0 "$(line_count "$forkhub_calls")"

# 3. Missing FORKHUB_BIN aborts fail-fast
capture stage FORKHUB_BIN="$SANDBOX/missing-forkhub" << 'EOF'
sync_forkhub_upstream
EOF
assert_status "missing forkhub binary aborts" 1
assert_stderr_has "missing forkhub reports path" "$SANDBOX/missing-forkhub"
assert_stderr_has "missing forkhub references stage 00-duos" "00-duos"
assert_eq "missing forkhub does not call gh" 0 "$(line_count "$gh_calls")"

# 4. Missing gh binary aborts fail-fast
capture stage BOOTSTRAP_GH_BIN="$SANDBOX/missing-gh" << 'EOF'
sync_forkhub_upstream
EOF
assert_status "missing gh binary aborts" 1
assert_stderr_has "missing gh reports binary" "$SANDBOX/missing-gh"
assert_stderr_has "missing gh references stage 0.2a" "0.2a"
assert_eq "missing gh does not call forkhub" 0 "$(line_count "$forkhub_calls")"

# 5. Unauthenticated gh aborts fail-fast without calling forkhub
capture stage STUB_GH_UNAUTH=1 << 'EOF'
sync_forkhub_upstream
EOF
assert_status "unauthenticated gh aborts" 1
assert_stderr_has "unauthenticated gh reports error" "GitHub CLI no autenticado"
assert_eq "unauthenticated gh calls gh auth status once" 1 "$(line_count "$gh_calls")"
assert_eq "unauthenticated gh does not call forkhub" 0 "$(line_count "$forkhub_calls")"

# 6. Authenticated gh runs upstream and sync-upstream --all with FORKHUB_CONF_DIR from forkhub.yaml
capture stage << 'EOF'
sync_forkhub_upstream
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "happy path succeeds" 0
assert_has "happy path logs completion" "$captured_stdout" "ya la flota de forks fue verificada y sincronizada contra upstream."
assert_has "happy path keeps CHANGES at 0" "$captured_stdout" "CHANGES=0"
assert_eq "happy path calls forkhub twice" 2 "$(line_count "$forkhub_calls")"
assert_has "upstream receives configured FORKHUB_CONF_DIR" "$(< "$forkhub_calls")" "${SANDBOX}/fleet/repos.d|"
assert_has "upstream subcommand runs" "$(< "$forkhub_calls")" "|upstream"
assert_has "sync-upstream --all subcommand runs" "$(< "$forkhub_calls")" "|sync-upstream --all"

# 7. FORKHUB_CONF_DIR env override propagates to forkhub
capture stage FORKHUB_CONF_DIR="$SANDBOX/override/repos.d" << 'EOF'
sync_forkhub_upstream
EOF
assert_status "FORKHUB_CONF_DIR override succeeds" 0
assert_has "override reaches forkhub" "$(< "$forkhub_calls")" "${SANDBOX}/override/repos.d|"

# 8. Under root, as_invoker_forkhub drops to INVOKING_USER with HOME and FORKHUB_CONF_DIR
capture stage PATH="$stub_dir:$PATH" << 'EOF'
is_root() { return 0; }
INVOKING_USER="tester"
USER_HOME="/tmp/tester-home"
sync_forkhub_upstream
EOF
assert_status "root drop to invoking user succeeds" 0
assert_eq "sudo is invoked for gh and both forkhub commands" 3 "$(line_count "$sudo_calls")"
assert_has "sudo drops to INVOKING_USER with HOME and FORKHUB_CONF_DIR" "$(< "$sudo_calls")" "-u tester env HOME=/tmp/tester-home FORKHUB_CONF_DIR=${SANDBOX}/fleet/repos.d ${stub_dir}/forkhub upstream"
assert_has "sudo runs sync-upstream --all with FORKHUB_CONF_DIR" "$(< "$sudo_calls")" "-u tester env HOME=/tmp/tester-home FORKHUB_CONF_DIR=${SANDBOX}/fleet/repos.d ${stub_dir}/forkhub sync-upstream --all"

# 9. Non-fatal failure in forkhub upstream logs warning and still runs sync-upstream --all
capture stage STUB_UPSTREAM_RC=7 << 'EOF'
sync_forkhub_upstream
EOF
assert_status "failing forkhub upstream is non-fatal" 0
assert_stderr_has "failing upstream logs WARN tag" "[WARN]"
assert_stderr_has "failing upstream names command and exit code" "forkhub upstream devolvió exit 7"
assert_stderr_has "failing upstream logs summary warning" "terminó con advertencias"
assert_eq "sync-upstream --all still runs after upstream failure" 2 "$(line_count "$forkhub_calls")"

# 10. Non-fatal failure in forkhub sync-upstream --all logs warning and exits 0
capture stage STUB_SYNC_RC=3 << 'EOF'
sync_forkhub_upstream
EOF
assert_status "failing forkhub sync-upstream is non-fatal" 0
assert_stderr_has "failing sync-upstream logs WARN tag" "[WARN]"
assert_stderr_has "failing sync-upstream names command and exit code" "forkhub sync-upstream --all devolvió exit 3"
assert_eq "both forkhub commands ran" 2 "$(line_count "$forkhub_calls")"

# 11. Chezmoi entry renders hash of forkhub.yaml and runs from a temporary copy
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
assert_eq "chezmoi entry invokes forkhub twice" 2 "$(line_count "$forkhub_calls")"

capture env -u CHEZMOI_SOURCE_DIR bash "$rendered"
assert_status "chezmoi entry fails without CHEZMOI_SOURCE_DIR" 1
assert_stderr_has "missing CHEZMOI_SOURCE_DIR is reported" "CHEZMOI_SOURCE_DIR"
