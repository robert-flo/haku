#!/usr/bin/env bash
# Evaluates whether a CI run can use the fast-path dev -> main promotion gate
# or must execute the full 3-job validation suite.

set -Eeuo pipefail

readonly WORKFLOW_FILE="${WORKFLOW_FILE:-ci.yml}"
readonly -a REQUIRED_JOBS=(
  "Run Pre-Commit Hooks"
  "Validate changed shell scripts"
  "Run Docker E2E tests"
)

emit_result() {
  local run_full="$1"
  local mode="$2"
  local reason="$3"
  local verified_run_id="${4:-}"
  local verified_sha="${5:-}"

  if [[ -n ${GITHUB_OUTPUT:-} ]]; then
    {
      printf 'run_full=%s\n' "$run_full"
      printf 'mode=%s\n' "$mode"
      printf 'reason=%s\n' "$reason"
      printf 'verified_run_id=%s\n' "$verified_run_id"
      printf 'verified_sha=%s\n' "$verified_sha"
    } >> "$GITHUB_OUTPUT"
  fi

  printf 'run_full=%s\n' "$run_full"
  printf 'mode=%s\n' "$mode"
  printf 'reason=%s\n' "$reason"
  if [[ -n $verified_run_id ]]; then
    printf 'verified_run_id=%s\n' "$verified_run_id"
    printf 'verified_sha=%s\n' "$verified_sha"
  fi

  if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
    {
      printf '### CI Promotion Gate\n\n'
      printf '| Field | Value |\n'
      printf '| --- | --- |\n'
      printf '| Mode | %s |\n' "$mode"
      printf '| Run full suite | %s |\n' "$run_full"
      printf '| Reason | %s |\n' "$reason"
      if [[ -n $verified_run_id ]]; then
        printf '| Verified dev run | %s (%s) |\n' "$verified_run_id" "$verified_sha"
      fi
      printf '\n'
    } >> "$GITHUB_STEP_SUMMARY"
  fi
}

is_fast_path_eligible() {
  local event_name="${EVENT_NAME:-}"
  local base_ref="${BASE_REF:-}"
  local head_ref="${HEAD_REF:-}"
  local head_repo="${HEAD_REPO:-}"
  local repository="${GITHUB_REPOSITORY:-}"
  local ref="${GITHUB_REF:-}"

  if [[ $event_name == "pull_request" && $base_ref == "main" && $head_ref == "dev" && -n $repository && $head_repo == "$repository" ]]; then
    return 0
  fi

  if [[ $event_name == "push" && $ref == "refs/heads/main" ]]; then
    return 0
  fi

  return 1
}

explain_full_reason() {
  local event_name="${EVENT_NAME:-}"
  local base_ref="${BASE_REF:-}"
  local head_ref="${HEAD_REF:-}"
  local head_repo="${HEAD_REPO:-}"
  local repository="${GITHUB_REPOSITORY:-}"
  local ref="${GITHUB_REF:-}"

  if [[ $event_name == "pull_request" ]]; then
    if [[ $base_ref == "dev" ]]; then
      printf 'PR targeting dev requires full CI'
    elif [[ $base_ref == "main" && $head_ref != "dev" ]]; then
      printf 'Direct PR to main from %s (non-dev) requires full CI' "${head_ref:-unknown}"
    elif [[ $base_ref == "main" && $head_repo != "$repository" ]]; then
      printf 'Cross-repository PR to main requires full CI'
    else
      printf 'PR targeting %s requires full CI' "${base_ref:-unknown}"
    fi
    return 0
  fi

  if [[ $event_name == "push" && $ref == "refs/heads/dev" ]]; then
    printf 'Push to dev requires full CI'
    return 0
  fi

  if [[ $event_name == "workflow_dispatch" ]]; then
    printf 'Manual workflow_dispatch requires full CI'
    return 0
  fi

  printf 'Event %s requires full CI' "${event_name:-unknown}"
}

has_all_required_jobs() {
  local jobs_json="$1"
  local job_name=""
  local matched=""

  for job_name in "${REQUIRED_JOBS[@]}"; do
    matched=$(jq -r --arg name "$job_name" \
      '[.jobs[]? | select(.name == $name and .status == "completed" and .conclusion == "success")] | length' \
      <<< "$jobs_json" 2> /dev/null || echo "0")
    if ((matched < 1)); then
      return 1
    fi
  done

  return 0
}

find_verified_dev_run() {
  local repository="$1"
  local target_tree="$2"
  local runs_json=""
  local candidates=""
  local run_id=""
  local head_sha=""
  local commit_tree=""
  local jobs_json=""

  runs_json=$(gh api \
    "repos/${repository}/actions/workflows/${WORKFLOW_FILE}/runs?branch=dev&status=completed&per_page=20" \
    2> /dev/null || true)
  if [[ -z $runs_json ]]; then
    return 1
  fi

  candidates=$(jq -r \
    '.workflow_runs[]? | select(.conclusion == "success" and .event != "pull_request") | "\(.id)\t\(.head_sha)"' \
    <<< "$runs_json" 2> /dev/null || true)
  if [[ -z $candidates ]]; then
    return 1
  fi

  while IFS=$'\t' read -r run_id head_sha; do
    if [[ -z $run_id || -z $head_sha ]]; then
      continue
    fi

    commit_tree=$(gh api \
      "repos/${repository}/git/commits/${head_sha}" \
      --jq '.tree.sha' 2> /dev/null || true)
    if [[ $commit_tree != "$target_tree" ]]; then
      continue
    fi

    jobs_json=$(gh api \
      "repos/${repository}/actions/runs/${run_id}/jobs?per_page=100" \
      2> /dev/null || true)
    if [[ -z $jobs_json ]]; then
      continue
    fi

    if has_all_required_jobs "$jobs_json"; then
      printf '%s\t%s\n' "$run_id" "$head_sha"
      return 0
    fi
  done <<< "$candidates"

  return 1
}

main() {
  local reason=""
  local repository="${GITHUB_REPOSITORY:-}"
  local target_tree="${TARGET_TREE_SHA:-}"
  local verified=""
  local verified_run_id=""
  local verified_sha=""

  if ! is_fast_path_eligible; then
    reason=$(explain_full_reason)
    emit_result "true" "full" "$reason"
    return 0
  fi

  if [[ -z $repository || -z $target_tree ]]; then
    emit_result "true" "full" "Missing repository or target tree SHA; falling back to full CI"
    return 0
  fi

  verified=$(find_verified_dev_run "$repository" "$target_tree" || true)
  if [[ -n $verified ]]; then
    IFS=$'\t' read -r verified_run_id verified_sha <<< "$verified"
    emit_result \
      "false" \
      "fast-promotion" \
      "Verified green full CI run ${verified_run_id} on dev for tree ${target_tree}" \
      "$verified_run_id" \
      "$verified_sha"
    return 0
  fi

  emit_result \
    "true" \
    "full" \
    "No completed green full CI run found on dev for tree ${target_tree}; running full CI"
}

main "$@"
