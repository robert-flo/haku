#!/usr/bin/env bash
# Loading the runtime: entries, constants, configuration, and paths.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

# capture sets this. Shellcheck does not follow the sourced helper.
captured_stdout=""

capture "$HAKU_ROOT/bin/haku" --help
assert_status "bin/haku loads the runtime and prints help" 0
assert_stdout_has() { assert_has "$1" "$captured_stdout" "$2"; }
assert_stdout_has "bin/haku help names the launcher" "sudo haku [OPCIONES]"

ln -s -- "$HAKU_ROOT/bin/haku" "$SANDBOX/haku"
capture "$SANDBOX/haku" --help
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
assert_stdout "the system paths come from the settings file" $'/z\n/z/pj-omarchy\n/z/fo-omarchy\n/etc/pacman.conf\n/etc/pacman.d\n/etc/sudoers.d\n/etc/forkhub/repos.d'

capture with_runtime ZROOT=/sandbox/z FORKHUB_CONF_DIR=/sandbox/forkhub << 'EOF'
printf '%s\n' "$WORKSPACE_DIR" "$DEV_DIR" "$FORKHUB_SYS_DIR"
EOF
assert_stdout "the workspaces follow an overridden ZROOT" $'/sandbox/z/pj-omarchy\n/sandbox/z/fo-omarchy\n/sandbox/forkhub'

capture with_runtime OMARCHY_WORKSPACE_DIR=/sandbox/workspace << 'EOF'
printf '%s\n' "$WORKSPACE_DIR"
EOF
assert_stdout "OMARCHY_WORKSPACE_DIR overrides the workspace" "/sandbox/workspace"

capture with_runtime DRY_RUN=true ROLE=padre CHANGES=7 SKIP_FORK_SYNC=true << 'EOF'
printf '%s\n' "$DRY_RUN" "[$ROLE]" "$CHANGES" "$SKIP_FORK_SYNC" "${#EXTRA_USERS[@]}" "${#CLEANUP_FILES[@]}"
EOF
assert_stdout "the run state starts clean, except the SKIP_FORK_SYNC switch" $'false\n[]\n0\ntrue\n0\n0'

capture with_runtime << 'EOF'
printf '%s\n' "$FORKHUB_BIN" "$FORKHUB_REPO_CONFS" "$SECRETS_UNLOCK_BIN" "$VENDORED_KEY"
EOF
assert_stdout "forkhub and secrets point at the installed duo commands, and the vendored key is the repository asset" $'/usr/bin/forkhub\n/etc/forkhub/repos.d\n/usr/bin/aur-secrets\n'"$HAKU_ROOT/assets/keys/omarchy-personal-repo.pub.asc"

capture with_runtime << 'EOF'
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/lib/load.sh"
configure_tmpdir
configure_tmpdir
printf 'loaded twice\n'
printf '%s\n' "$CHANGES"
EOF
assert_status "loading twice and preparing TMPDIR twice succeeds" 0
assert_stdout "loading twice does not repeat work or count a change" $'loaded twice\n0'

settings="$HAKU_ROOT/dotfiles/.chezmoidata/runtime.json"

cp -- "$settings" "$SANDBOX/edited.json"
jq '.runtime.signing_key.key_id = "EDITEDKEY"' "$SANDBOX/edited.json" > "$SANDBOX/edited-next.json"
mv -- "$SANDBOX/edited-next.json" "$SANDBOX/edited.json"
capture with_runtime HAKU_CONFIG_FILE="$SANDBOX/edited.json" KEY_ID=forged << 'EOF'
printf '%s\n' "$KEY_ID"
EOF
assert_stdout "an edited settings file changes a fixed constant, and the environment still cannot" "EDITEDKEY"

sandbox_data missing-zroot storage.yaml > "$SANDBOX/missing-zroot.dir" << 'EOF'
storage:
  tmp_root: /zt/.tmp
EOF
missing_zroot_dir="$(< "$SANDBOX/missing-zroot.dir")"
capture with_runtime -u ZROOT HAKU_DATA_DIR="$missing_zroot_dir" << 'EOF'
printf 'resumed\n'
EOF
assert_status "a missing required setting aborts" 1
assert_stdout "nothing runs after a missing setting" ""
assert_stderr_has "the missing setting is named" "storage.zroot"

capture with_runtime ZROOT=/sandbox/z HAKU_DATA_DIR="$missing_zroot_dir" << 'EOF'
printf '%s\n' "$ZROOT"
EOF
assert_status "an environment override still needs the settings file to be complete" 1

printf '{not json\n' > "$SANDBOX/broken.json"
capture with_runtime HAKU_CONFIG_FILE="$SANDBOX/broken.json" << 'EOF'
printf 'resumed\n'
EOF
assert_status "invalid JSON aborts" 1
assert_stderr_has "the invalid settings file is reported" "not a valid JSON object"

capture with_runtime HAKU_CONFIG_FILE="$SANDBOX/absent.json" << 'EOF'
printf 'resumed\n'
EOF
assert_status "a missing settings file aborts" 1
assert_stderr_has "the missing settings file is reported" "does not exist"

jq '.runtime.paths.vendored_key = "assets/keys/missing.pub.asc"' "$settings" > "$SANDBOX/missing-key-path.json"
capture with_runtime HAKU_CONFIG_FILE="$SANDBOX/missing-key-path.json" << 'EOF'
printf 'resumed\n'
EOF
assert_status "a missing vendored key aborts" 1
assert_stdout "nothing runs after a missing vendored key" ""
assert_stderr_has "the missing vendored key is reported" "The vendored public key $HAKU_ROOT/assets/keys/missing.pub.asc does not exist."

jq 'del(.runtime.paths.vendored_key)' "$settings" > "$SANDBOX/no-vendored-setting.json"
capture with_runtime HAKU_CONFIG_FILE="$SANDBOX/no-vendored-setting.json" << 'EOF'
printf 'resumed\n'
EOF
assert_status "a missing vendored key setting aborts" 1
assert_stderr_has "the missing vendored key setting is named" "runtime.paths.vendored_key"
