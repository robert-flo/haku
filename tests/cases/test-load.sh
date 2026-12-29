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
printf '%s\n' "$ZROOT" "$WORKSPACE_DIR" "$DEV_DIR" "$PACMAN_CONF" "$PACMAN_D" "$SUDOERS_D" "$FORKHUB_REPOS_DIR"
EOF
assert_stdout "the system paths come from the configuration files" $'/z\n/z/pj-omarchy\n/z/fo-omarchy\n/etc/pacman.conf\n/etc/pacman.d\n/etc/sudoers.d\n/etc/forkhub/repos.d'

capture with_runtime ZROOT=/sandbox/z FORKHUB_CONF_DIR=/sandbox/forkhub << 'EOF'
printf '%s\n' "$WORKSPACE_DIR" "$DEV_DIR" "$FORKHUB_REPOS_DIR"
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

capture with_runtime HAKU_SKIP_FORK_SYNC=1 << 'EOF'
printf '%s\n' "$SKIP_FORK_SYNC"
EOF
assert_stdout "HAKU_SKIP_FORK_SYNC=1 enables the fork-sync skip" "true"

capture with_runtime HAKU_SKIP_FORK_SYNC=0 << 'EOF'
printf '%s\n' "$SKIP_FORK_SYNC"
EOF
assert_stdout "HAKU_SKIP_FORK_SYNC=0 leaves fork sync enabled" "false"

capture with_runtime << 'EOF'
printf '%s\n' "$FORKHUB_BIN" "$FORKHUB_REPOS_DIR" "$SECRETS_UNLOCK_BIN" "$VENDORED_KEY"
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

sandbox_data edited-key pacman-repo.yaml > "$SANDBOX/edited-key.dir" << 'EOF'
pacman_repo:
  signing_key:
    key_id: EDITEDKEY
    fingerprint: 14EDEAC8B295BB30CA6249A9E954119B629B58F6
    key_url: https://rf-2027.github.io/omarchy-personal-repo/keys/omarchy-personal-repo.pub.asc
    vendored: assets/keys/omarchy-personal-repo.pub.asc
  retired_key:
    key_id: 76AFFCC217DB9FC4
    fingerprint: CD92AB07B1D24DC9A74EB60E76AFFCC217DB9FC4
  pacman_conf: /etc/pacman.conf
  pacman_d: /etc/pacman.d
  repo_name: omarchy-personal
  sig_level: Required DatabaseOptional
  servers:
    - 'https://rf-2027.github.io/omarchy-personal-repo/stable/$arch'
    - 'https://github.com/rf-2027/omarchy-personal-repo/releases/download/pkg-stable'
  dropin_file: omarchy-personal.conf
  dev_flag_file: omarchy-personal-dev.flag
  hook_dir: .config/omarchy/hooks/pre-refresh-pacman.d
  hook_file: 10-omarchy-personal
  sync_db: /var/lib/pacman/sync/omarchy-personal.db
  ignore_pkgs: [omarchy-dev, omarchy-settings-dev]
  include_anchors: [omarchy, core]
EOF
edited_key_dir="$(< "$SANDBOX/edited-key.dir")"
capture with_runtime HAKU_DATA_DIR="$edited_key_dir" KEY_ID=forged << 'EOF'
printf '%s\n' "$KEY_ID"
EOF
assert_stdout "an edited data file changes a fixed constant, and the environment still cannot" "EDITEDKEY"

sandbox_data missing-zroot storage.yaml > "$SANDBOX/missing-zroot.dir" << 'EOF'
storage:
  tmp_root: /zt/.tmp
EOF
missing_zroot_dir="$(< "$SANDBOX/missing-zroot.dir")"
capture with_runtime -u ZROOT HAKU_DATA_DIR="$missing_zroot_dir" << 'EOF'
printf 'resumed\n'
EOF
assert_status "a missing required value aborts" 1
assert_stdout "nothing runs after a missing value" ""
assert_stderr_has "the missing value is named" "storage.zroot"

capture with_runtime ZROOT=/sandbox/z HAKU_DATA_DIR="$missing_zroot_dir" << 'EOF'
printf '%s\n' "$ZROOT"
EOF
assert_status "an environment override still needs the data file to be complete" 1

sandbox_data missing-key-path pacman-repo.yaml > "$SANDBOX/missing-key-path.dir" << 'EOF'
pacman_repo:
  signing_key:
    key_id: E954119B629B58F6
    fingerprint: 14EDEAC8B295BB30CA6249A9E954119B629B58F6
    key_url: https://rf-2027.github.io/omarchy-personal-repo/keys/omarchy-personal-repo.pub.asc
    vendored: assets/keys/missing.pub.asc
  retired_key:
    key_id: 76AFFCC217DB9FC4
    fingerprint: CD92AB07B1D24DC9A74EB60E76AFFCC217DB9FC4
  pacman_conf: /etc/pacman.conf
  pacman_d: /etc/pacman.d
  repo_name: omarchy-personal
  sig_level: Required DatabaseOptional
  servers:
    - 'https://rf-2027.github.io/omarchy-personal-repo/stable/$arch'
    - 'https://github.com/rf-2027/omarchy-personal-repo/releases/download/pkg-stable'
  dropin_file: omarchy-personal.conf
  dev_flag_file: omarchy-personal-dev.flag
  hook_dir: .config/omarchy/hooks/pre-refresh-pacman.d
  hook_file: 10-omarchy-personal
  sync_db: /var/lib/pacman/sync/omarchy-personal.db
  ignore_pkgs: [omarchy-dev, omarchy-settings-dev]
  include_anchors: [omarchy, core]
EOF
missing_key_dir="$(< "$SANDBOX/missing-key-path.dir")"
capture with_runtime HAKU_DATA_DIR="$missing_key_dir" << 'EOF'
printf 'resumed\n'
EOF
assert_status "a missing vendored key aborts" 1
assert_stdout "nothing runs after a missing vendored key" ""
assert_stderr_has "the missing vendored key is reported" "the vendored public key $HAKU_ROOT/assets/keys/missing.pub.asc does not exist."

sandbox_data no-vendored-key pacman-repo.yaml > "$SANDBOX/no-vendored-key.dir" << 'EOF'
pacman_repo:
  signing_key:
    key_id: E954119B629B58F6
    fingerprint: 14EDEAC8B295BB30CA6249A9E954119B629B58F6
    key_url: https://rf-2027.github.io/omarchy-personal-repo/keys/omarchy-personal-repo.pub.asc
  retired_key:
    key_id: 76AFFCC217DB9FC4
    fingerprint: CD92AB07B1D24DC9A74EB60E76AFFCC217DB9FC4
  pacman_conf: /etc/pacman.conf
  pacman_d: /etc/pacman.d
  repo_name: omarchy-personal
  sig_level: Required DatabaseOptional
  servers:
    - 'https://rf-2027.github.io/omarchy-personal-repo/stable/$arch'
    - 'https://github.com/rf-2027/omarchy-personal-repo/releases/download/pkg-stable'
  dropin_file: omarchy-personal.conf
  dev_flag_file: omarchy-personal-dev.flag
  hook_dir: .config/omarchy/hooks/pre-refresh-pacman.d
  hook_file: 10-omarchy-personal
  sync_db: /var/lib/pacman/sync/omarchy-personal.db
  ignore_pkgs: [omarchy-dev, omarchy-settings-dev]
  include_anchors: [omarchy, core]
EOF
no_vendored_dir="$(< "$SANDBOX/no-vendored-key.dir")"
capture with_runtime HAKU_DATA_DIR="$no_vendored_dir" << 'EOF'
printf 'resumed\n'
EOF
assert_status "a missing vendored key entry aborts" 1
assert_stderr_has "the missing vendored key entry is named" "pacman_repo.signing_key.vendored"
assert_stderr_has "the missing vendored key entry names the file" "pacman-repo.yaml"
