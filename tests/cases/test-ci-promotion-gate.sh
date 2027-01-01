#!/usr/bin/env bash
# ==============================================================================
# test-ci-promotion-gate.sh — Verifies .github/scripts/ci-promotion-gate.sh
# across all branch/event paths using an offline stub for `gh`.
# ==============================================================================
set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
GATE_SCRIPT="$REPO_ROOT/.github/scripts/ci-promotion-gate.sh"

PASS_COUNT=0
FAIL_COUNT=0

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  printf '  [PASS] %s\n' "$1"
}

fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  printf '  [FAIL] %s\n' "$1" >&2
}

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/bin"

cat << 'STUB' > "$WORK/bin/gh"
#!/usr/bin/env bash
set -Eeuo pipefail

if [[ ${1:-} != "api" ]]; then
  exit 1
fi

endpoint="${2:-}"
case "$endpoint" in
  *"/actions/workflows/"*"/runs"*)
    cat "$MOCK_RUNS_FILE"
    ;;
  *"/git/commits/"*)
    sha="${endpoint##*/}"
    tree="$(jq -r --arg s "$sha" '.[$s] // empty' "$MOCK_TREES_FILE")"
    printf '%s\n' "$tree"
    ;;
  *"/actions/runs/"*"/jobs"*)
    rest="${endpoint#*/actions/runs/}"
    run_id="${rest%%/jobs*}"
    jq --arg id "$run_id" '.[$id] // {"jobs":[]}' "$MOCK_JOBS_FILE"
    ;;
  *)
    exit 1
    ;;
esac
STUB
chmod +x "$WORK/bin/gh"

cat << 'JSON' > "$WORK/runs-green.json"
{
  "workflow_runs": [
    {
      "id": 9001,
      "event": "push",
      "head_branch": "dev",
      "head_sha": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      "conclusion": "success"
    },
    {
      "id": 9002,
      "event": "push",
      "head_branch": "dev",
      "head_sha": "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
      "conclusion": "success"
    }
  ]
}
JSON

cat << 'JSON' > "$WORK/trees.json"
{
  "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa": "1111111111111111111111111111111111111111",
  "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb": "2222222222222222222222222222222222222222"
}
JSON

cat << 'JSON' > "$WORK/jobs.json"
{
  "9001": {
    "jobs": [
      {"name": "Verify dev CI", "status": "completed", "conclusion": "success"},
      {"name": "Run Pre-Commit Hooks", "status": "completed", "conclusion": "success"},
      {"name": "Validate changed shell scripts", "status": "completed", "conclusion": "success"},
      {"name": "Run Docker E2E tests", "status": "completed", "conclusion": "success"},
      {"name": "CI Gate", "status": "completed", "conclusion": "success"}
    ]
  },
  "9002": {
    "jobs": [
      {"name": "Verify dev CI", "status": "completed", "conclusion": "success"},
      {"name": "Run Pre-Commit Hooks", "status": "completed", "conclusion": "skipped"},
      {"name": "Validate changed shell scripts", "status": "completed", "conclusion": "skipped"},
      {"name": "Run Docker E2E tests", "status": "completed", "conclusion": "skipped"},
      {"name": "CI Gate", "status": "completed", "conclusion": "success"}
    ]
  }
}
JSON

run_gate() {
  local out_file="$WORK/out.txt"
  : > "$out_file"
  PATH="$WORK/bin:$PATH" \
    MOCK_RUNS_FILE="$WORK/runs-green.json" \
    MOCK_TREES_FILE="$WORK/trees.json" \
    MOCK_JOBS_FILE="$WORK/jobs.json" \
    GITHUB_OUTPUT="$out_file" \
    "$@" "$GATE_SCRIPT" > /dev/null
  cat "$out_file"
}

assert_output() {
  local label="$1"
  local output="$2"
  local expected_run_full="$3"
  local expected_mode="$4"

  if grep -qx "run_full=${expected_run_full}" <<< "$output" &&
    grep -qx "mode=${expected_mode}" <<< "$output"; then
    pass "$label"
  else
    fail "$label (got: $(tr '\n' ' ' <<< "$output"))"
  fi
}

out=""

out=$(run_gate env \
  EVENT_NAME="pull_request" \
  BASE_REF="dev" \
  HEAD_REF="feat/example" \
  HEAD_REPO="robert-flo/haku" \
  GITHUB_REPOSITORY="robert-flo/haku" \
  GITHUB_REF="refs/pull/10/merge" \
  TARGET_TREE_SHA="1111111111111111111111111111111111111111")
assert_output "PR targeting dev runs full CI" "$out" "true" "full"

out=$(run_gate env \
  EVENT_NAME="push" \
  GITHUB_REPOSITORY="robert-flo/haku" \
  GITHUB_REF="refs/heads/dev" \
  TARGET_TREE_SHA="1111111111111111111111111111111111111111")
assert_output "push to dev runs full CI" "$out" "true" "full"

out=$(run_gate env \
  EVENT_NAME="workflow_dispatch" \
  GITHUB_REPOSITORY="robert-flo/haku" \
  GITHUB_REF="refs/heads/main" \
  TARGET_TREE_SHA="1111111111111111111111111111111111111111")
assert_output "workflow_dispatch runs full CI" "$out" "true" "full"

out=$(run_gate env \
  EVENT_NAME="pull_request" \
  BASE_REF="main" \
  HEAD_REF="hotfix/urgent" \
  HEAD_REPO="robert-flo/haku" \
  GITHUB_REPOSITORY="robert-flo/haku" \
  GITHUB_REF="refs/pull/11/merge" \
  TARGET_TREE_SHA="1111111111111111111111111111111111111111")
assert_output "direct hotfix PR to main (head != dev) runs full CI" "$out" "true" "full"

out=$(run_gate env \
  EVENT_NAME="pull_request" \
  BASE_REF="main" \
  HEAD_REF="dev" \
  HEAD_REPO="someone-else/haku" \
  GITHUB_REPOSITORY="robert-flo/haku" \
  GITHUB_REF="refs/pull/12/merge" \
  TARGET_TREE_SHA="1111111111111111111111111111111111111111")
assert_output "fork PR with head=dev to main runs full CI" "$out" "true" "full"

out=$(run_gate env \
  EVENT_NAME="pull_request" \
  BASE_REF="main" \
  HEAD_REF="dev" \
  HEAD_REPO="robert-flo/haku" \
  GITHUB_REPOSITORY="robert-flo/haku" \
  GITHUB_REF="refs/pull/13/merge" \
  TARGET_TREE_SHA="1111111111111111111111111111111111111111")
assert_output "PR dev -> main with verified green dev tree uses fast-promotion" "$out" "false" "fast-promotion"

out=$(run_gate env \
  EVENT_NAME="pull_request" \
  BASE_REF="main" \
  HEAD_REF="dev" \
  HEAD_REPO="robert-flo/haku" \
  GITHUB_REPOSITORY="robert-flo/haku" \
  GITHUB_REF="refs/pull/14/merge" \
  TARGET_TREE_SHA="2222222222222222222222222222222222222222")
assert_output "PR dev -> main rejects dev run whose heavy jobs were skipped" "$out" "true" "full"

out=$(run_gate env \
  EVENT_NAME="pull_request" \
  BASE_REF="main" \
  HEAD_REF="dev" \
  HEAD_REPO="robert-flo/haku" \
  GITHUB_REPOSITORY="robert-flo/haku" \
  GITHUB_REF="refs/pull/15/merge" \
  TARGET_TREE_SHA="9999999999999999999999999999999999999999")
assert_output "PR dev -> main with unverified tree runs full CI" "$out" "true" "full"

out=$(run_gate env \
  EVENT_NAME="push" \
  GITHUB_REPOSITORY="robert-flo/haku" \
  GITHUB_REF="refs/heads/main" \
  TARGET_TREE_SHA="1111111111111111111111111111111111111111")
assert_output "push to main with verified green dev tree uses fast-promotion" "$out" "false" "fast-promotion"

out=$(run_gate env \
  EVENT_NAME="push" \
  GITHUB_REPOSITORY="robert-flo/haku" \
  GITHUB_REF="refs/heads/main" \
  TARGET_TREE_SHA="9999999999999999999999999999999999999999")
assert_output "push to main with unverified tree runs full CI" "$out" "true" "full"

printf '\nResults: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
((FAIL_COUNT == 0))
