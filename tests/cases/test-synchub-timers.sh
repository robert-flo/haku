#!/usr/bin/env bash
# Unit tests for runtime/lib/synchub.sh (hook 30-synchub-timers).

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

STATE_DIR="$TMP_DIR/enabled"
mkdir -p "$STATE_DIR"
LOG_FILE="$TMP_DIR/systemctl.log"
: > "$LOG_FILE"

FAKE_SYSTEMCTL="$TMP_DIR/fake-systemctl"
cat > "$FAKE_SYSTEMCTL" << SH
#!/usr/bin/env bash
set -euo pipefail
echo "\$*" >> "$LOG_FILE"
if [[ "\${1:-}" == "is-enabled" ]]; then
  unit="\${3:-}"
  [[ -f "$STATE_DIR/\$unit" ]]
elif [[ "\${1:-}" == "enable" ]]; then
  unit="\${3:-}"
  : > "$STATE_DIR/\$unit"
fi
SH
chmod +x "$FAKE_SYSTEMCTL"

# Load runtime helpers
export HAKU_ROOT="$REPO_ROOT"
export RF_TMP_ROOT="$TMP_DIR"
export SYNCHUB_SYSTEMCTL_BIN="$FAKE_SYSTEMCTL"
export SYNCHUB_CONFIG_FILE="$TMP_DIR/missing.conf"
export SYNCHUB_REMOTE_SECTION="gdrive"
# shellcheck source=runtime/lib/load.sh
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/runtime/lib/load.sh"

# 1. Missing rclone.conf -> skips cleanly (CHANGES=0)
CHANGES=0
# shellcheck disable=SC2034
DRY_RUN=false
SYNCHUB_TIMERS=(boveda idalia)
converge_synchub_timers > /dev/null
assert_eq "ausencia de rclone.conf omite timers" "0" "$CHANGES"

# 2. Placeholder rclone.conf -> skips cleanly (CHANGES=0)
cat > "$TMP_DIR/placeholder.conf" << 'EOF'
[gdrive]
type = drive
client_id = TU_CLIENT_ID.apps.googleusercontent.com
EOF
SYNCHUB_CONFIG_FILE="$TMP_DIR/placeholder.conf"
CHANGES=0
converge_synchub_timers > /dev/null
assert_eq "plantilla sin credenciales omite timers" "0" "$CHANGES"

# 3. Real config + DRY_RUN=true -> counts 2 changes without enabling
cat > "$TMP_DIR/real.conf" << 'EOF'
[gdrive]
type = drive
client_id = real-id.apps.googleusercontent.com
token = {"access_token":"real-tok","token_type":"Bearer"}
EOF
SYNCHUB_CONFIG_FILE="$TMP_DIR/real.conf"
CHANGES=0
DRY_RUN=true
converge_synchub_timers > /dev/null
assert_eq "dry-run cuenta 2 timers pendientes" "2" "$CHANGES"
assert_eq "dry-run no habilita boveda" "0" "$(test -f "$STATE_DIR/synchub@boveda.timer" && echo 1 || echo 0)"

# 4. Real config + apply -> enables both timers
CHANGES=0
# shellcheck disable=SC2034
DRY_RUN=false
converge_synchub_timers > /dev/null
assert_eq "apply habilita 2 timers" "2" "$CHANGES"
assert_eq "boveda habilitado" "1" "$(test -f "$STATE_DIR/synchub@boveda.timer" && echo 1 || echo 0)"
assert_eq "idalia habilitado" "1" "$(test -f "$STATE_DIR/synchub@idalia.timer" && echo 1 || echo 0)"

# 5. Idempotency -> second run has CHANGES=0
CHANGES=0
converge_synchub_timers > /dev/null
assert_eq "segunda corrida es idempotente (CHANGES=0)" "0" "$CHANGES"

# 6. Empty timer list -> CHANGES=0
# shellcheck disable=SC2034
SYNCHUB_TIMERS=()
CHANGES=0
converge_synchub_timers > /dev/null
assert_eq "lista vacía de timers sale con CHANGES=0" "0" "$CHANGES"

echo "Resumen test-synchub-timers: ${PASS} OK, ${FAIL} FAIL"
((FAIL == 0))
