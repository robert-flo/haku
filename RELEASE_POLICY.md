# Pull Request and Branching Policy

This file is the canonical source for the repository's branch and pull-request policy. `AGENTS.md` links back to this policy.

## Branch model

This repository uses `main` as the published branch and `dev` as the branch that receives auxiliary work.

All changes must follow this path:

```text
auxiliary branch/worktree → pull request → dev → release branch → main
```

## Rules for branches

- Make changes on an auxiliary branch and open a pull request into `dev`.
- An auxiliary branch may have many commits. Keep it linear.
- `dev` receives the auxiliary branch and keeps those commits. Do not squash them into `dev`.
- `main` receives only from `dev`, as one commit, through a merge commit.
- Before that merge, put the new work of `dev` into one commit on a release branch based on `main`.
- Merge that release branch into `main` with `--no-ff`. Do not use GitHub squash merge: it leaves one commit with one parent, and the side tree does not appear.
- Direct commits and pushes to `main` are not allowed.
- Before merging, rebase the branch onto its remote base. Do not merge the base into the branch.
- After a rebase, update the remote branch only with `git push --force-with-lease`. Do not use `git push --force`.
- After `main` has the merge commit, update `dev` to that same point.
- Temporary branches are deleted after their pull requests are merged, unless Roberto says otherwise.
- The pull request must describe the validations run.

```text
*    merge commit on main
|\
| *  one commit, the squash of dev
|/
*    main before the merge
```

This policy is enforced only by convention, not by a tool. The Quality Gate checks format and lint, but it does not block direct commits to `main`. Until branch protection exists, follow it as if it were blocked.

## Repository bootstrap

After cloning, run:

```bash
make repository-bootstrap
```

This installs the local Quality Gate. In haku, `CONFIGURE_REMOTE=1` is not included: do not change `main` protection with that command.

## Commit messages

Write commit messages as `COMMIT_MESSAGE_GUIDELINES.md` says: Conventional Commits, with the Gitmoji after the colon.
