#!/usr/bin/env bash
# Chezmoi stage entries: verifies that each run_onchange entry re-renders only
# when its own domain data file changes, including comments.

set -Eeuo pipefail

# shellcheck source=tests/lib/assert.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/assert.sh"

# render_entries <source_dir> <out_dir> renders every .tmpl entry under
# .chezmoiscripts using an isolated chezmoi config.
render_entries() {
  local source_dir="$1"
  local out_dir="$2"
  local entry=""
  local rel=""
  local dest=""
  local -a entries=()

  mapfile -t entries < <(find "$source_dir/.chezmoiscripts" -type f -name '*.tmpl' | sort)
  if ((${#entries[@]} == 0)); then
    fail "no .tmpl entries found under $source_dir/.chezmoiscripts"
  fi

  for entry in "${entries[@]}"; do
    rel="${entry#"$source_dir/.chezmoiscripts/"}"
    dest="$out_dir/$rel"
    mkdir -p -- "${dest%/*}"
    chezmoi --source "$source_dir" --config "$SANDBOX/no-chezmoi.toml" \
      execute-template < "$entry" > "$dest"
  done
}

# changed_entries <case_name> <data_file> <line> copies dotfiles/, renders all
# entries, appends <line> to .chezmoidata/<data_file>, renders again, and prints
# the relative paths of entries whose rendered output changed.
changed_entries() {
  local case_name="$1"
  local data_file="$2"
  local line="$3"
  local case_dir="$SANDBOX/$case_name"
  local src_dir="$case_dir/dotfiles"
  local before_dir="$case_dir/before"
  local after_dir="$case_dir/after"
  local before_file=""
  local rel=""
  local -a files=()

  mkdir -p -- "$case_dir"
  cp -R -- "$HAKU_ROOT/dotfiles" "$src_dir"

  render_entries "$src_dir" "$before_dir"
  printf '%s\n' "$line" >> "$src_dir/.chezmoidata/$data_file"
  render_entries "$src_dir" "$after_dir"

  mapfile -t files < <(find "$before_dir" -type f | sort)
  for before_file in "${files[@]}"; do
    rel="${before_file#"$before_dir/"}"
    if ! cmp -s -- "$before_file" "$after_dir/$rel"; then
      printf '%s\n' "$rel"
    fi
  done
}

changed="$(changed_entries duos-comment duos.yaml "# trigger duos re-run")"
assert_eq "changing duos.yaml changes only the rendered 00-duos entry" \
  "00-auth/run_onchange_before_00-duos.sh.tmpl" \
  "$changed"

changed="$(changed_entries workstation-comment workstation.yaml "# trigger re-run")"
assert_eq "changing workstation.yaml changes the rendered workstation entries" \
  "00-auth/run_onchange_before_00a-users.sh.tmpl
00-auth/run_onchange_before_01-sudoers.sh.tmpl
01-system/run_onchange_before_05-hardware.sh.tmpl
01-system/run_onchange_before_06-amnesic.sh.tmpl
01-system/run_onchange_before_07-sddm.sh.tmpl" \
  "$changed"

changed="$(changed_entries bootstrap-comment bootstrap.yaml "# trigger bootstrap re-run")"
assert_eq "changing bootstrap.yaml changes only the rendered 02-bootstrap entry" \
  "00-auth/run_onchange_before_02-bootstrap.sh.tmpl" \
  "$changed"

changed="$(changed_entries forkhub-comment forkhub.yaml "# trigger forkhub re-run")"
assert_eq "changing forkhub.yaml changes only the rendered 03-forkhub entry" \
  "00-auth/run_onchange_before_03-forkhub.sh.tmpl" \
  "$changed"

changed="$(changed_entries stack-comment stack.yaml "# trigger stack re-run")"
assert_eq "changing stack.yaml changes only the rendered 01-stack entry" \
  "02-stack/run_onchange_after_01-stack.sh.tmpl" \
  "$changed"

changed="$(changed_entries storage-comment storage.yaml "# trigger storage re-run")"
assert_eq "changing storage.yaml changes only the rendered 01-storage, 02-workspace-perms, and 02-workspace-links entries" \
  $'01-system/run_onchange_before_01-storage.sh.tmpl\n02-workspace/run_onchange_before_02-workspace-perms.sh.tmpl\n02-workspace/run_onchange_before_03-workspace-links.sh.tmpl' \
  "$changed"

changed="$(changed_entries workspace-comment workspace.yaml "# trigger workspace re-run")"
assert_eq "changing workspace.yaml changes only the rendered 02-workspace entries" \
  $'02-workspace/run_onchange_before_01-workspace.sh.tmpl\n02-workspace/run_onchange_before_02-workspace-perms.sh.tmpl\n02-workspace/run_onchange_before_03-workspace-links.sh.tmpl\n02-workspace/run_onchange_before_04-omarchy-dev-link.sh.tmpl' \
  "$changed"

changed="$(changed_entries pacman-repo-comment pacman-repo.yaml "# trigger keyring, pacman-repo, and pacman-hook re-run")"
assert_eq "changing pacman-repo.yaml changes only the rendered 02-keyring, 03-pacman-repo, and 04-pacman-hook entries" \
  $'01-system/run_onchange_before_02-keyring.sh.tmpl\n01-system/run_onchange_before_03-pacman-repo.sh.tmpl\n01-system/run_onchange_before_04-pacman-hook.sh.tmpl' \
  "$changed"

changed="$(changed_entries preflight-comment omarchy-preflight.yaml "# trigger omarchy-dev-link and omarchy-hija re-run")"
assert_eq "changing omarchy-preflight.yaml changes only the rendered 04-omarchy-dev-link and 05-omarchy-hija entries" \
  $'02-workspace/run_onchange_before_04-omarchy-dev-link.sh.tmpl\n02-workspace/run_onchange_before_05-omarchy-hija.sh.tmpl' \
  "$changed"

changed="$(changed_entries converge-comment converge.yaml "# trigger converge-layers re-run")"
assert_eq "changing converge.yaml changes only the rendered 02-converge-layers entry" \
  "02-stack/run_onchange_after_02-converge-layers.sh.tmpl" \
  "$changed"
