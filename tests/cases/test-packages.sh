#!/usr/bin/env bash
# Unit tests for runtime/lib/packages.sh and assets/packages.json integrity.

set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

PASS=0
FAIL=0

assert_eq() {
  local label="$1" expected="$2" actual="$3"
  if [[ $expected == "$actual" ]]; then
    echo "[OK]   $label"
    PASS=$((PASS + 1))
  else
    echo "[FAIL] $label (esperado='$expected', actual='$actual')" >&2
    FAIL=$((FAIL + 1))
  fi
}

assert_true() {
  local label="$1"
  shift
  if "$@"; then
    echo "[OK]   $label"
    PASS=$((PASS + 1))
  else
    echo "[FAIL] $label" >&2
    FAIL=$((FAIL + 1))
  fi
}

# 1. Real assets/packages.json integrity (ported from test-packages-no-hypr-git.sh)
REAL_MANIFEST="$REPO_ROOT/assets/packages.json"
assert_true "assets/packages.json exists" test -f "$REAL_MANIFEST"
assert_true "assets/packages.json is valid JSON" jq empty "$REAL_MANIFEST"

dups="$(jq -r '.packages | to_entries[] | .value[]' "$REAL_MANIFEST" | sort | uniq -d)"
assert_eq "assets/packages.json has 0 duplicate packages" "" "$dups"

forbidden="$(jq -r '.packages | to_entries[] | .value[]' "$REAL_MANIFEST" | grep -E '^(aquamarine-git|hypr.*-git)$' || true)"
assert_eq "assets/packages.json has 0 forbidden aquamarine-git/hypr*-git" "" "$forbidden"

# 2. Load runtime and test converge_packages with mocks
export RF_TMP_ROOT="$TMP_DIR/tmp"
mkdir -p "$RF_TMP_ROOT"

HAKU_ROOT="$REPO_ROOT"
# shellcheck source=runtime/lib/load.sh
# shellcheck disable=SC1091 # the sourced file is resolved at runtime
source "$HAKU_ROOT/runtime/lib/load.sh"

MOCK_MANIFEST="$TMP_DIR/packages.json"
cat > "$MOCK_MANIFEST" << 'EOF'
{
  "packages": {
    "official": ["git", "ripgrep"],
    "personal": ["omarchy-personal/herdr", "omarchy-personal/ravn-wt"],
    "aur": ["yay-pkg-a"]
  }
}
EOF

STATE_INSTALLED="$TMP_DIR/installed.txt"
STATE_JAVA="$TMP_DIR/java.txt"
STATE_HERDR_UP="$TMP_DIR/herdr_up"
CALL_LOG="$TMP_DIR/calls.log"
PACMAN_OP_LOG="$TMP_DIR/pacman-ops.log"
printf 'git\nherdr\n' > "$STATE_INSTALLED"
printf 'java-17-openjdk\n' > "$STATE_JAVA"
: > "$STATE_HERDR_UP"
: > "$CALL_LOG"
: > "$PACMAN_OP_LOG"

MOCK_BIN="$TMP_DIR/bin"
mkdir -p "$MOCK_BIN" "$TMP_DIR/jvm/java-21-openjdk"

cat > "$MOCK_BIN/pacman" << EOF
#!/usr/bin/env bash
case "\${1:-}" in
  -Qi)
    grep -Fxq "\$2" "$STATE_INSTALLED"
    ;;
  -Sy)
    printf 'pacman %s\n' "\$*" >> "$PACMAN_OP_LOG"
    exit 0
    ;;
  -Si)
    printf 'pacman %s\n' "\$*" >> "$PACMAN_OP_LOG"
    exit 0
    ;;
  -Qu)
    [[ "\${2:-}" == "herdr" && -f "$STATE_HERDR_UP" ]]
    ;;
  -S)
    printf 'pacman %s\n' "\$*" >> "$CALL_LOG"
    shift
    for arg in "\$@"; do
      [[ \$arg == -* ]] && continue
      printf '%s\n' "\${arg##*/}" >> "$STATE_INSTALLED"
      [[ \${arg##*/} == "herdr" ]] && rm -f "$STATE_HERDR_UP"
    done
    ;;
esac
EOF

cat > "$MOCK_BIN/yay" << EOF
#!/usr/bin/env bash
printf 'yay %s\n' "\$*" >> "$CALL_LOG"
shift
for arg in "\$@"; do
  [[ \$arg == -* ]] && continue
  printf '%s\n' "\${arg##*/}" >> "$STATE_INSTALLED"
done
EOF

cat > "$MOCK_BIN/archlinux-java" << EOF
#!/usr/bin/env bash
case "\${1:-}" in
  get) cat "$STATE_JAVA" ;;
  set)
    printf 'archlinux-java %s\n' "\$*" >> "$CALL_LOG"
    printf '%s\n' "\$2" > "$STATE_JAVA"
    ;;
esac
EOF

cat > "$MOCK_BIN/git" << EOF
#!/usr/bin/env bash
printf 'git %s\n' "\$*" >> "$CALL_LOG"
mkdir -p "\${@: -1}/.git"
EOF

chmod +x "$MOCK_BIN/pacman" "$MOCK_BIN/yay" "$MOCK_BIN/archlinux-java" "$MOCK_BIN/git"

export PACKAGES_FILE="$MOCK_MANIFEST"
export PACKAGES_PACMAN_BIN="$MOCK_BIN/pacman"
export PACKAGES_YAY_BIN="$MOCK_BIN/yay"
export PACKAGES_JAVA_BIN="$MOCK_BIN/archlinux-java"
export PACKAGES_JAVA21_DIR="$TMP_DIR/jvm/java-21-openjdk"
export PACKAGES_GIT_BIN="$MOCK_BIN/git"
export PACKAGES_WALLPAPER_DIR="$TMP_DIR/wallpapers"

# Dry-run: detects all 6 changes (ripgrep, ravn-wt, herdr, yay-pkg-a, java21, wallpapers) without mutating
export DRY_RUN=true
CHANGES=0
converge_packages
assert_eq "Dry-run detects 6 pending changes" "6" "$CHANGES"
assert_eq "Dry-run performs 0 mutations" "0" "$(wc -l < "$CALL_LOG" | tr -d ' ')"
assert_eq "Dry-run does not run pacman -Sy" "0" "$(grep -c '^pacman -Sy' "$PACMAN_OP_LOG" || true)"

# Run 1: applies all 6 changes
: > "$PACMAN_OP_LOG"
export DRY_RUN=false
CHANGES=0
converge_packages
assert_eq "Run 1 applies 6 changes" "6" "$CHANGES"
sy_line="$(grep -n '^pacman -Sy ' "$PACMAN_OP_LOG" | head -n 1 | cut -d: -f1)"
si_line="$(grep -n '^pacman -Si ' "$PACMAN_OP_LOG" | head -n 1 | cut -d: -f1)"
assert_true "Run 1 executes pacman -Sy before pacman -Si" bash -c '[[ -n "$1" && -n "$2" ]] && (( $1 < $2 ))' _ "$sy_line" "$si_line"
assert_true "pacman installed ripgrep, ravn-wt, and upgraded herdr" grep -q '^pacman -S --needed --noconfirm ripgrep omarchy-personal/ravn-wt herdr$' "$CALL_LOG"
assert_true "yay installed yay-pkg-a" grep -q '^yay -S --needed --noconfirm yay-pkg-a$' "$CALL_LOG"
assert_eq "Java 21 set as default" "java-21-openjdk" "$(cat "$STATE_JAVA")"
assert_true "wallpapers repo cloned" test -d "$TMP_DIR/wallpapers/.git"

# Run 2: strictly idempotent (CHANGES=0, no new calls)
prev_calls="$(wc -l < "$CALL_LOG" | tr -d ' ')"
CHANGES=0
converge_packages
assert_eq "Run 2 is strictly idempotent (CHANGES=0)" "0" "$CHANGES"
assert_eq "Run 2 makes 0 extra tool calls" "$prev_calls" "$(wc -l < "$CALL_LOG" | tr -d ' ')"

echo "---"
echo "Resultado test-packages: $PASS OK, $FAIL FAIL"
((FAIL == 0))
