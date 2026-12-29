#!/usr/bin/env bash
# Editable YAML/JSON configuration loader: runtime/lib/config.sh.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

# capture sets this. Shellcheck does not follow the sourced helper.
captured_stdout=""

# 1. Real data loads cleanly.
capture with_runtime << 'EOF'
printf '%s\n' \
  "$(config_get workstation.admin_group)" \
  "$(config_get storage.zroot)" \
  "$(config_file workstation.admin_group)"
EOF
assert_status "real data loads cleanly" 0
assert_stdout "real data returns runtime values and file owner" $'wheel\n/z\nworkstation.yaml'

# 2. A file that trespasses into another domain aborts and names file and keys.
sandbox_data trespass storage.yaml > "$SANDBOX/trespass.dir" << 'EOF'
storage:
  zroot: /z
duos:
  forkhub_bin: /usr/bin/forkhub
EOF
trespass_dir="$(< "$SANDBOX/trespass.dir")"
capture with_runtime HAKU_DATA_DIR="$trespass_dir" << 'EOF'
printf 'resumed\n'
EOF
assert_status "a file trespassing into another domain aborts" 1
assert_stdout "nothing runs after domain trespass" ""
assert_stderr_has "trespass names the file" "storage.yaml"
assert_stderr_has "trespass names the expected domain" "must hold only the key storage"
assert_stderr_has "trespass names the trespassed key" "duos"

# 3. Malformed YAML aborts.
sandbox_data malformed broken.yaml > "$SANDBOX/malformed.dir" << 'EOF'
broken:
  key: [unterminated
EOF
malformed_dir="$(< "$SANDBOX/malformed.dir")"
capture with_runtime HAKU_DATA_DIR="$malformed_dir" << 'EOF'
printf 'resumed\n'
EOF
assert_status "malformed YAML aborts" 1
assert_stderr_has "malformed YAML reports cannot read" "cannot read"

# 4. Domain file with hyphens maps to underscores, and hidden files are ignored.
sandbox_data sample sample.yaml > "$SANDBOX/sample.dir" << 'EOF'
sample:
  enabled: true
  disabled: false
  empty: ""
  nothing: null
  nested:
    leaf: ok
  unquoted_num: 0.10
  quoted_num: "0.10"
  with_tab: "a\tb"
  with_newline: "a\nb"
  key_id: "REALKEY"
  env_val: "from-file"
  abs_path: "/opt/tool"
  home_path: "~/x"
  rel_path: "assets/keys/test.asc"
  empty_list: []
  items:
    - one
    - two
  bad_list_empty:
    - one
    - ""
  not_a_list: "scalar"
  records:
    - name: alpha
      url: "https://example.invalid/a"
      bin: alpha-bin
    - name: beta
      url: "https://example.invalid/b"
      bin: beta-bin
  records_missing_field:
    - name: alpha
      url: "https://example.invalid/a"
  records_with_tab:
    - name: "bad\tname"
      url: "https://example.invalid/a"
      bin: bad-bin
EOF
sample_dir="$(< "$SANDBOX/sample.dir")"
sandbox_data sample .hidden-note > /dev/null << 'EOF'
ignored: yes
EOF

capture with_runtime HAKU_DATA_DIR="$sample_dir" << 'EOF'
printf '%s\n' \
  "$(config_get sample.enabled)" \
  "$(config_get sample.disabled)" \
  "$(config_get sample.quoted_num)" \
  "$(config_get omarchy_preflight.enabled)" \
  "$(config_file omarchy_preflight.enabled)"
EOF
assert_status "booleans, quoted numbers, and hyphenated domain files load" 0
assert_stdout "booleans return true/false and hyphenated files map to underscore domain" $'true\nfalse\n0.10\ntrue\nomarchy-preflight.yaml'

# 5. Missing key, empty string, null, object, unquoted number, tab, newline abort
# and name the path and the file.
for bad_key in sample.missing sample.empty sample.nothing sample.nested sample.unquoted_num sample.with_tab sample.with_newline; do
  capture with_runtime HAKU_DATA_DIR="$sample_dir" << EOF
config_get "$bad_key"
EOF
  assert_status "$bad_key aborts" 1
  assert_stderr_has "$bad_key names the path" "$bad_key"
  assert_stderr_has "$bad_key names the file" "sample.yaml"
done

capture with_runtime HAKU_DATA_DIR="$sample_dir" << 'EOF'
config_get missing_domain.key
EOF
assert_status "missing domain key aborts" 1
assert_stderr_has "missing domain names path" "missing_domain.key"
assert_stderr_has "missing domain names expected yaml file" "missing-domain.yaml (missing)"

# 6. config_array: empty list, string list, record list, and invalid cases.
capture with_runtime HAKU_DATA_DIR="$sample_dir" << 'EOF'
declare -ga OUT=()
config_array OUT sample.empty_list
printf 'empty=%d\n' "${#OUT[@]}"
config_array OUT sample.empty_list name url
printf 'empty_records=%d\n' "${#OUT[@]}"
config_array OUT sample.items
printf 'items=%d:%s,%s\n' "${#OUT[@]}" "${OUT[0]}" "${OUT[1]}"
config_array OUT sample.records name url bin
printf 'records=%d\n' "${#OUT[@]}"
for row in "${OUT[@]}"; do
  IFS=$'\t' read -r name url bin <<< "$row"
  printf '%s|%s|%s\n' "$name" "$url" "$bin"
done
EOF
assert_status "config_array handles empty lists, values, and tab-joined records" 0
assert_stdout "config_array output matches" $'empty=0\nempty_records=0\nitems=2:one,two\nrecords=2\nalpha|https://example.invalid/a|alpha-bin\nbeta|https://example.invalid/b|beta-bin'

capture with_runtime HAKU_DATA_DIR="$sample_dir" << 'EOF'
declare -ga OUT=()
config_array OUT sample.bad_list_empty
EOF
assert_status "list with empty item aborts" 1
assert_stderr_has "empty list item names path" "sample.bad_list_empty"
assert_stderr_has "empty list item names file" "sample.yaml"

capture with_runtime HAKU_DATA_DIR="$sample_dir" << 'EOF'
declare -ga OUT=()
config_array OUT sample.not_a_list
EOF
assert_status "non-list aborts" 1
assert_stderr_has "non-list names path" "sample.not_a_list"
assert_stderr_has "non-list names file" "sample.yaml"

capture with_runtime HAKU_DATA_DIR="$sample_dir" << 'EOF'
declare -ga OUT=()
config_array OUT sample.records_missing_field name url bin
EOF
assert_status "record missing a field aborts" 1
assert_stderr_has "missing record field names path" "sample.records_missing_field"
assert_stderr_has "missing record field names file" "sample.yaml"

capture with_runtime HAKU_DATA_DIR="$sample_dir" << 'EOF'
declare -ga OUT=()
config_array OUT sample.records_with_tab name url bin
EOF
assert_status "record with a tab in a field aborts" 1
assert_stderr_has "record with tab names path" "sample.records_with_tab"
assert_stderr_has "record with tab names file" "sample.yaml"

# 7. --env override wins when set and non-empty, key stays required; without
# --env a constant ignores the environment.
capture with_runtime -u MY_OVERRIDE HAKU_DATA_DIR="$sample_dir" << 'EOF'
config_get --env MY_OVERRIDE sample.env_val
EOF
assert_status "--env falls back to file when unset" 0
assert_stdout "--env uses file value" "from-file"

capture with_runtime HAKU_DATA_DIR="$sample_dir" MY_OVERRIDE="from-env" << 'EOF'
config_get --env MY_OVERRIDE sample.env_val
EOF
assert_status "--env uses environment when set" 0
assert_stdout "--env returns environment value" "from-env"

capture with_runtime HAKU_DATA_DIR="$sample_dir" MY_OVERRIDE="from-env" << 'EOF'
config_get --env MY_OVERRIDE sample.missing
EOF
assert_status "--env still requires key in file" 1
assert_stderr_has "--env missing key names path" "sample.missing"
assert_stderr_has "--env missing key names file" "sample.yaml"

capture with_runtime HAKU_DATA_DIR="$sample_dir" KEY_ID=forged << 'EOF'
config_get sample.key_id
EOF
assert_status "constant read without --env succeeds" 0
assert_stdout "constant read without --env ignores environment" "REALKEY"

# 8. config_path: absolute stays, ~/x uses USER_HOME even when HOME points
# elsewhere, relative hangs from anchor.
other_home="$SANDBOX/other-home"
mkdir -p -- "$other_home"
capture with_runtime HAKU_DATA_DIR="$sample_dir" HOME="$other_home" << 'EOF'
[[ $USER_HOME != "$HOME" ]] || {
  printf 'expected USER_HOME != HOME (%s)\n' "$USER_HOME" >&2
  exit 1
}
printf '%s\n' \
  "$(config_path sample.abs_path /anchor)" \
  "$(config_path sample.home_path /anchor)" \
  "$(config_path sample.rel_path /anchor)"
printf 'USER_HOME=%s\n' "$USER_HOME"
EOF
assert_status "config_path resolves absolute, home, and relative paths" 0
expected_user_home="${captured_stdout##*USER_HOME=}"
actual_paths="${captured_stdout%$'\n'USER_HOME=*}"
assert_eq "config_path resolves absolute, ~/ under USER_HOME, and relative under anchor" \
  $'/opt/tool\n'"$expected_user_home"$'/x\n/anchor/assets/keys/test.asc' \
  "$actual_paths"

# 9. A personal ~/.config/chezmoi/chezmoi.toml with [data] in sandbox HOME
# changes no value.
chezmoi_home="$SANDBOX/chezmoi-home"
mkdir -p -- "$chezmoi_home/.config/chezmoi"
cat > "$chezmoi_home/.config/chezmoi/chezmoi.toml" << 'EOF'
[data]
[data.workstation]
admin_group = "hijacked"
[data.sample]
env_val = "hijacked"
EOF
capture with_runtime HAKU_DATA_DIR="$sample_dir" HOME="$chezmoi_home" << 'EOF'
printf '%s\n' \
  "$(config_get workstation.admin_group)" \
  "$(config_get sample.env_val)"
EOF
assert_status "personal chezmoi.toml is ignored" 0
assert_stdout "personal chezmoi.toml [data] changes no value" $'wheel\nfrom-file'

# 10. A PATH without chezmoi aborts with the install command.
no_chezmoi_bin="$SANDBOX/no-chezmoi-bin"
mkdir -p -- "$no_chezmoi_bin"
for tool in bash env id getent jq mktemp dirname readlink cat; do
  tool_path="$(command -v "$tool")"
  ln -s -- "$tool_path" "$no_chezmoi_bin/$tool"
done
capture with_runtime -u CHEZMOI_EXECUTABLE PATH="$no_chezmoi_bin" << 'EOF'
printf 'resumed\n'
EOF
assert_status "PATH without chezmoi aborts" 1
assert_stdout "nothing runs when chezmoi is missing" ""
assert_stderr_has "missing chezmoi prints the install command" "sudo pacman -S --needed chezmoi"

# 11. An HAKU_DATA_DIR that does not exist or does not end in .chezmoidata aborts.
bad_dir="$SANDBOX/not-chezmoidata"
mkdir -p -- "$bad_dir"
capture with_runtime HAKU_DATA_DIR="$bad_dir" << 'EOF'
printf 'resumed\n'
EOF
assert_status "HAKU_DATA_DIR not ending in .chezmoidata aborts" 1
assert_stdout "nothing runs after bad HAKU_DATA_DIR" ""
assert_stderr_has "bad HAKU_DATA_DIR is reported" "is not a .chezmoidata directory."

capture with_runtime HAKU_DATA_DIR="$SANDBOX/absent/.chezmoidata" << 'EOF'
printf 'resumed\n'
EOF
assert_status "missing HAKU_DATA_DIR aborts" 1
assert_stdout "nothing runs after missing HAKU_DATA_DIR" ""
assert_stderr_has "missing HAKU_DATA_DIR is reported" "is not a .chezmoidata directory."

# 12. Future domains (synchub, grown storage and workstation, secrets.bundle)
# load and resolve from the real data files, and secrets.bundle resolves under
# the invoking user's home even when HOME points elsewhere.
capture with_runtime HOME="$other_home" << 'EOF'
[[ $USER_HOME != "$HOME" ]] || {
  printf 'expected USER_HOME != HOME (%s)\n' "$USER_HOME" >&2
  exit 1
}
declare -ga timers=() watchers=() monitored=() units=() disposable=()
config_array timers synchub.timers
config_array watchers synchub.watchers
config_array monitored storage.monitored_dirs
config_array units storage.watcher_units
config_array disposable workstation.disposable_users
IFS=,
printf '%s\n' \
  "owner=$(config_file synchub.bin)" \
  "synchub.bin=$(config_get synchub.bin)" \
  "synchub.config_file=$(config_get synchub.config_file)" \
  "synchub.remote_section=$(config_get synchub.remote_section)" \
  "synchub.btrfs_attach_unit=$(config_get synchub.btrfs_attach_unit)" \
  "synchub.timers=${timers[*]}" \
  "synchub.watchers=${watchers[*]}" \
  "storage.monitored_dirs=${monitored[*]}" \
  "storage.watcher_units=${units[*]}" \
  "storage.rclone_mount.cloud_dir=$(config_get storage.rclone_mount.cloud_dir)" \
  "storage.rclone_mount.config_file=$(config_get storage.rclone_mount.config_file)" \
  "storage.rclone_mount.remote_section=$(config_get storage.rclone_mount.remote_section)" \
  "storage.rclone_mount.unit=$(config_get storage.rclone_mount.unit)" \
  "workstation.disposable_users=${#disposable[@]}" \
  "secrets.bundle.raw=$(config_get secrets.bundle)" \
  "secrets.bundle.path=$(config_path secrets.bundle /anchor)" \
  "USER_HOME=$USER_HOME"
EOF
assert_status "future domain files load and resolve" 0
future_user_home="${captured_stdout##*USER_HOME=}"
future_values="${captured_stdout%$'\n'USER_HOME=*}"
cat > "$SANDBOX/expected-future.txt" << EOF
owner=synchub.yaml
synchub.bin=/usr/bin/synchub
synchub.config_file=/etc/rclone/rclone.conf
synchub.remote_section=gdrive
synchub.btrfs_attach_unit=synchub-btrfs-attach.service
synchub.timers=boveda,idalia,tries,uploads-gracie,vaughan
synchub.watchers=tries
storage.monitored_dirs=/z,/z-drive,/z-home-repos,/zt,/z/android-projects,/opt/android-sdk
storage.watcher_units=z-perms,z-drive-perms,z-home-repos-perms,zt-perms,android-projects-perms,android-sdk-perms
storage.rclone_mount.cloud_dir=/z-drive/cloud
storage.rclone_mount.config_file=/etc/rclone/rclone.conf
storage.rclone_mount.remote_section=gdrive
storage.rclone_mount.unit=rclone-gdrive-mount.service
workstation.disposable_users=0
secrets.bundle.raw=~/.local/share/haku-secrets/bundle.age
secrets.bundle.path=${future_user_home}/.local/share/haku-secrets/bundle.age
EOF
expected_future="$(< "$SANDBOX/expected-future.txt")"
assert_eq "future domains and secrets.bundle resolve to expected values" "$expected_future" "$future_values"
