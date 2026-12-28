#!/usr/bin/env bash
# Loading the runtime: entries, constants, configuration, and paths.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

capture "$HAKU_ROOT/bin/haku"
assert_status "bin/haku loads the runtime and finishes" 0
assert_stdout "bin/haku prints nothing without commands" ""

ln -s -- "$HAKU_ROOT/bin/haku" "$SANDBOX/haku"
capture "$SANDBOX/haku"
assert_status "bin/haku works through a symlink" 0

entry="$HAKU_ROOT/dotfiles/.chezmoiscripts/00-runtime/run_before_00-load-runtime.sh"
cp -- "$entry" "$SANDBOX/chezmoi-entry"
capture env CHEZMOI_SOURCE_DIR="$HAKU_ROOT/dotfiles" bash "$SANDBOX/chezmoi-entry" < /dev/null
assert_status "the chezmoi entry loads the runtime from a temporary copy" 0
assert_stdout "the chezmoi entry prints nothing" ""

capture env -u CHEZMOI_SOURCE_DIR bash "$SANDBOX/chezmoi-entry"
assert_status "the chezmoi entry refuses to run outside chezmoi" 1
assert_stderr_has "the missing CHEZMOI_SOURCE_DIR is reported" "CHEZMOI_SOURCE_DIR"

capture with_runtime KEY_ID=forged META_REPO_URL=forged << 'EOF'
printf '%s %s\n' "$KEY_ID" "$META_REPO_URL"
EOF
assert_stdout "the environment cannot override the constants" "E954119B629B58F6 https://github.com/rf-2027/pj-omarchy.git"

capture with_runtime << 'EOF'
KEY_ID=forged
EOF
assert_status "a constant cannot be reassigned" 1

capture with_runtime -u ZROOT -u OMARCHY_WORKSPACE_DIR -u DEV_DIR -u PACMAN_CONF -u PACMAN_D -u SUDOERS_D -u FORKHUB_CONF_DIR << 'EOF'
printf '%s\n' "$ZROOT" "$WORKSPACE_DIR" "$DEV_DIR" "$PACMAN_CONF" "$PACMAN_D" "$SUDOERS_D" "$FORKHUB_SYS_DIR"
EOF
assert_stdout "the system paths have their defaults" $'/z\n/z/pj-omarchy\n/z/fo-omarchy\n/etc/pacman.conf\n/etc/pacman.d\n/etc/sudoers.d\n/etc/forkhub/repos.d'

capture with_runtime ZROOT=/sandbox/z FORKHUB_CONF_DIR=/sandbox/forkhub << 'EOF'
printf '%s\n' "$WORKSPACE_DIR" "$DEV_DIR" "$FORKHUB_SYS_DIR"
EOF
assert_stdout "the workspaces follow ZROOT" $'/sandbox/z/pj-omarchy\n/sandbox/z/fo-omarchy\n/sandbox/forkhub'

capture with_runtime OMARCHY_WORKSPACE_DIR=/sandbox/workspace << 'EOF'
printf '%s\n' "$WORKSPACE_DIR"
EOF
assert_stdout "OMARCHY_WORKSPACE_DIR overrides the workspace" "/sandbox/workspace"

capture with_runtime DRY_RUN=true ROLE=padre CHANGES=7 SKIP_FORK_SYNC=true << 'EOF'
printf '%s\n' "$DRY_RUN" "[$ROLE]" "$CHANGES" "$SKIP_FORK_SYNC" "${#EXTRA_USERS[@]}" "${#CLEANUP_FILES[@]}"
EOF
assert_stdout "the run state starts clean, except the SKIP_FORK_SYNC switch" $'false\n[]\n0\ntrue\n0\n0'

capture with_runtime << 'EOF'
printf '%s\n' "$HAKU_ROOT" "$VENDORED_KEY" "$FORKHUB_BIN" "$FORKHUB_REPO_CONFS" "$SECRETS_UNLOCK_BIN"
EOF
assert_stdout "the reserved paths live inside the haku repository" "$HAKU_ROOT
$HAKU_ROOT/runtime/assets/keys/omarchy-personal-repo.pub.asc
$HAKU_ROOT/runtime/scripts/forkhub
$HAKU_ROOT/runtime/assets/forkhub/repos.d
$HAKU_ROOT/runtime/scripts/desbloquear-secretos"

capture with_runtime << 'EOF'
source "$HAKU_ROOT/runtime/lib/load.sh"
printf 'loaded twice\n'
EOF
assert_stdout "loading the runtime twice is a no-op" "loaded twice"
