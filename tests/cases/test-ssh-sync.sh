#!/usr/bin/env bash
# Opt-in SSH identity sync (hook 25-ssh-sync) and ssh-sync.yaml loader.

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

src_dir="$SANDBOX/admin-ssh"
home_base="$SANDBOX/homes"
mkdir -p -- "$src_dir" "$home_base/alice" "$home_base/bob"

printf 'SYNTHETIC-PRIV\n' > "$src_dir/id_ed25519"
printf 'ssh-ed25519 SYNTHETIC-PUB alice@local\n' > "$src_dir/id_ed25519.pub"
printf 'alice@local ssh-ed25519 SYNTHETIC-PUB alice@local\n' > "$src_dir/allowed_signers"
printf 'Host github.com\n' > "$src_dir/config"
printf 'github.com ssh-ed25519 FAKE\n' > "$src_dir/known_hosts"
chmod 600 "$src_dir/id_ed25519"
chmod 644 "$src_dir/id_ed25519.pub" "$src_dir/allowed_signers" "$src_dir/config" "$src_dir/known_hosts"

stage() {
  with_runtime SSH_SYNC_SRC_DIR="$src_dir" SSH_SYNC_HOME_BASE="$home_base" "$@"
}

# 1. Disabled by default -> no-op, CHANGES=0
capture stage << 'EOF'
converge_ssh_sync
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "disabled ssh-sync succeeds" 0
assert_changes "disabled ssh-sync keeps CHANGES at 0" 0
assert_eq "disabled ssh-sync creates no target dir" 0 "$(test -d "$home_base/alice/.ssh" && echo 1 || echo 0)"

# 2. Refuses forbidden / disposable accounts
for bad in root guest sandbox niri-test nyxuri-upstream; do
  capture stage << EOF
SSH_SYNC_ENABLED=true
SSH_SYNC_USERS=($bad)
converge_ssh_sync
EOF
  assert_status "refuses forbidden user $bad" 1
done

# 3. Dry-run reports changes without writing
capture stage << 'EOF'
DRY_RUN=true
SSH_SYNC_ENABLED=true
SSH_SYNC_USERS=(alice)
converge_ssh_sync
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "dry-run succeeds" 0
assert_changes "dry-run counts 5 files" 5
assert_eq "dry-run creates no .ssh dir" 0 "$(test -d "$home_base/alice/.ssh" && echo 1 || echo 0)"

# 4. Run 1 copies all 5 files with strict permissions
capture stage << 'EOF'
SSH_SYNC_ENABLED=true
SSH_SYNC_USERS=(alice bob)
converge_ssh_sync
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "run 1 succeeds" 0
assert_changes "run 1 counts 10 files (2 users x 5 files)" 10
assert_eq ".ssh mode is 700" 700 "$(stat -c '%a' "$home_base/alice/.ssh")"
assert_eq "id_ed25519 mode is 600" 600 "$(stat -c '%a' "$home_base/alice/.ssh/id_ed25519")"
assert_eq "id_ed25519.pub mode is 644" 644 "$(stat -c '%a' "$home_base/alice/.ssh/id_ed25519.pub")"
assert_eq "allowed_signers exists for bob" 1 "$(test -f "$home_base/bob/.ssh/allowed_signers" && echo 1 || echo 0)"

# 5. Run 2 is strictly idempotent -> CHANGES=0
capture stage << 'EOF'
SSH_SYNC_ENABLED=true
SSH_SYNC_USERS=(alice bob)
converge_ssh_sync
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "run 2 succeeds" 0
assert_changes "run 2 keeps CHANGES at 0" 0

# 6. Drift repair (changed permission on id_ed25519)
chmod 644 "$home_base/alice/.ssh/id_ed25519"
capture stage << 'EOF'
SSH_SYNC_ENABLED=true
SSH_SYNC_USERS=(alice bob)
converge_ssh_sync
printf 'CHANGES=%s\n' "$CHANGES"
EOF
assert_status "drift repair succeeds" 0
assert_changes "drift repair counts 1 change" 1
assert_eq "drift repair restores 600" 600 "$(stat -c '%a' "$home_base/alice/.ssh/id_ed25519")"

# 7. Chezmoi entry carries ssh-sync.yaml hash and guards CHEZMOI_SOURCE_DIR
entry="$HAKU_ROOT/dotfiles/.chezmoiscripts/01-system/run_onchange_after_25-ssh-sync.sh.tmpl"
rendered="$(chezmoi --source "$HAKU_ROOT" --config "$SANDBOX/no-chezmoi.toml" execute-template < "$entry")"
cfg_hash="$(sha256sum "$HAKU_ROOT/dotfiles/.chezmoidata/ssh-sync.yaml")"
assert_has "entry carries ssh-sync.yaml hash" "$rendered" "ssh-sync.yaml hash: ${cfg_hash%% *}"

capture env -u CHEZMOI_SOURCE_DIR bash "$entry" < /dev/null
assert_status "entry outside chezmoi exits 1" 1
