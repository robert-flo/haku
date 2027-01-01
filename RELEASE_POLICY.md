# Pull Request and Branching Policy

This file is the canonical source for the repository's branch and pull-request policy. `AGENTS.md` links back to this policy.

## Branch model

This repository uses `main` as the published branch and `dev` as the integration branch that receives auxiliary work.

All regular changes follow this path:

```text
auxiliary branch/worktree → pull request → dev → pull request (dev → main) → main
```

## Rules for branches

- Make changes on an auxiliary branch and open a pull request into `dev`.
- An auxiliary branch may have many commits. Keep it linear.
- Every pull request into `dev` runs the full CI suite (`Run Pre-Commit Hooks`, `Validate changed shell scripts`, `Run Docker E2E tests`).
- Promote validated work from `dev` to `main` via a pull request (`base: main`, `head: dev`).
- Merge the `dev → main` promotion pull request without deleting `dev`, then fast-forward `dev` to `main` so both branches stay aligned.
- Direct commits and pushes to `main` are not allowed.
- Before merging an auxiliary branch, rebase it onto its remote base. Do not merge the base into the branch.
- After a rebase, update the remote branch only with `git push --force-with-lease`. Do not use `git push --force`.
- Temporary auxiliary branches are deleted after their pull requests are merged, unless Roberto says otherwise.
- The pull request must describe the validations run.

## Fast-path `dev → main` promotion and CI Gate

To avoid running duplicate heavy CI jobs (including Docker E2E) on a tree that already passed full validation in this repository, `.github/workflows/ci.yml` uses a two-stage gate (`Verify dev CI` → `CI Gate`):

| Trigger | Behavior |
| --- | --- |
| Pull request into `dev` | Runs all 3 heavy jobs (`Run Pre-Commit Hooks`, `Validate changed shell scripts`, `Run Docker E2E tests`). |
| Push to `dev` (post-merge or post-release fast-forward) | `Verify dev CI` checks the last 50 completed runs in the same repository (`head_repository.full_name == GITHUB_REPOSITORY`, never forks) for a green full CI run whose commit tree SHA (`git rev-parse HEAD^{tree}`) matches the pushed tree. When verified, the 3 heavy jobs are skipped; any new or unverified tree runs all 3 heavy jobs. |
| Pull request `dev → main` (same repository) | `Verify dev CI` verifies that the exact promoted tree SHA already passed all 3 heavy jobs in a completed same-repository run. When verified, the 3 heavy jobs are skipped and `CI Gate` passes in under 60 seconds. |
| Push to `main` after a validated `dev → main` merge | `Verify dev CI` matches the pushed commit's tree SHA against the verified green same-repository run and skips redundant heavy jobs. |
| Direct hotfix pull request into `main` (`head != dev`) or cross-repo PR | Runs all 3 heavy jobs unconditionally. |
| `dev → main` without green same-repository evidence or with a diverged merge tree | Falls back to running all 3 heavy jobs; never approves blindly. |
| Manual `workflow_dispatch` | Runs all 3 heavy jobs unconditionally. |

### Required status check compatibility

`CI Gate` (`ci-status`) runs with `if: always()` after `promotion-gate` and the 3 heavy jobs. It always finishes as `success` or `failure` (never `skipped` or `pending`), making `CI Gate` the single deterministic status check suitable for branch protection on `dev` and `main`.

## Repository bootstrap

After cloning, run:

```bash
make repository-bootstrap
```

This installs the local Quality Gate. In haku, `CONFIGURE_REMOTE=1` is not included: do not change `main` protection with that command.

## Commit messages

Write commit messages as `COMMIT_MESSAGE_GUIDELINES.md` says: Conventional Commits, with the Gitmoji after the colon.
