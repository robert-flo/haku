# AGENTS.md — haku

Guide for any agent or developer working in `robert-flo/haku`.

## Table of contents

1. [Repository structure and purpose](#repository-structure-and-purpose)
2. [One way](#one-way)
3. [Cycle](#cycle)
4. [Verification](#verification)
5. [Pull request history](#pull-request-history)
6. [Code embedded by the user](#code-embedded-by-the-user)
7. [Style](#style)
8. [Error handling](#error-handling)
9. [ShellCheck and script safety](#shellcheck-and-script-safety)
10. [Quality Gate](#quality-gate)
11. [Worktree workflow (development)](#worktree-workflow-development)
12. [Branching and release policy](#branching-and-release-policy)
13. [Task planning and skills workflow (Matt Pocock)](#task-planning-and-skills-workflow-matt-pocock)
14. [Task execution workflow](#task-execution-workflow)
15. [Git](#git)

## Repository structure and purpose

- `website/`: Daybook project. The build, the preview, and the deploy run from here. Edit the site here.
  - `scripts/build.sh`: prepares Daybook, builds the site, and runs the tests. `npm run build` invokes it.
  - `worker/`: Cloudflare Worker for the site.
  - `wrangler.jsonc`: Worker configuration.
  - `migrations/`: D1 migrations.
  - `vault`: symlink to `../vault`, so Daybook finds the vault from `website/`.
- `vault/`: Obsidian vault, at the root. The site content lives here.
  - `memos/`: memos.
  - `notes/`: notes and runbooks.
  - `pages/`: site pages.
  - `attachments/`: attachments.
  - `_templates/`: Daybook templates.
- `dotfiles/`: chezmoi. `.chezmoiroot` contains `dotfiles`.
- `Dockerfile`, `.dockerignore`, `make/docker.mk`: privileged Arch + systemd sandbox for end-to-end checks of `dotfiles/`; see "Verification".
- `tests/docker/`: checks that run inside the sandbox (`make docker-test`), not in `tests/run.sh`.
- `tui/`: reserved.
- `README.md`: minimal repository presentation.
- `AGENTS.md`: this guide.
- `GLOSSARY.md`: domain terms for the Quality Gate and this guide.
- `COMMIT_MESSAGE_GUIDELINES.md`: Conventional Commit format, with the Gitmoji after the colon.
- `RELEASE_POLICY.md`: branch and pull request policy.
- `LICENSE`: MITNC-1.1.
- `.directory`: folder icon.
- `rf-2027/haku-fo_daybook-vault`, branch `personal`, is the fork this site came from. Do not edit the site there. Make site edits in `website/` of this repository.
- Published site: <https://haku.25asab015.workers.dev/en_US/>

## One way

If there is more than one way to do the same thing, use the one this file names. If this file does not name one, ask Roberto before choosing.

- Make changes on an auxiliary branch and open a pull request into `dev`. `dev` keeps those commits. `main` receives `dev` as one commit, through a merge commit.
- Create the worktree with `ravn-wt`.
- Write commits as Roberto Flores, with no tool or agent signature.
- Write the commit message as `COMMIT_MESSAGE_GUIDELINES.md` says.

## Cycle

1. From the request, work out what must be done and which files that covers.
2. Change only what that requires.
3. Run verification.
4. If it fails, use that output to fix it and run verification again.
5. Stop when verification passes. If it cannot pass, leave the failure output.

## Verification

Run `make verify`. That command checks hygiene, documentation, and shell, and runs the site tests in `website/`.

If the change touches the site or the vault:

1. From `website/`, run `npm run build`.
   Done when: the command exits with code 0.
2. If a test fails and passes on retry, do not treat it as approved. Keep both outputs.
3. Open the changed page in the local preview. If no local server is listening, start one.
   Done when: the page opens and shows the change.
4. If the request includes publishing, deploy and open that page's production URL.
   Done when: the production URL responds and shows the change.
5. Report the file path and the preview link. If there was a deploy, the last link is production.
6. Ask Roberto whether to stop the local preview server. Do not stop it until he says yes, because he may keep iterating on what he is viewing. If he says yes, stop only that process.
   Done when: you asked, and if he said yes, that process is no longer listening.

If the change is only in `dotfiles/`, `tui/`, or documentation, do not build the site and do not start the preview. `make verify` is enough. Report the file path and that command's output. `tui/` does not have its own check yet.

If the change touches `dotfiles/` or `runtime/`, also run `make docker-test`. It builds the Arch sandbox image and runs `tests/docker/e2e.sh` inside a throwaway container as the unprivileged `tester` user: every `.tmpl` entry renders, the managed files apply into a clean home, the runtime base loads, and the repository test suite passes. It needs Docker on the host; it is not part of `make verify`.

For a manual trial of the full `chezmoi apply` — the system-mutating stages (duos, sudoers, bootstrap, forkhub, stack) — run `make docker-run`. It boots the same image with systemd, applies the managed files, and opens a `tester` shell where `chezmoi --source /opt/haku/dotfiles apply --force` runs the stages for real inside the sandbox. Exiting the shell destroys the container.

Both targets set `HAKU_SKIP_FORK_SYNC=1` inside the container, so a full apply skips the forkhub `sync-upstream` and never writes to real forks. It is the environment form of `bin/haku --skip-fork-sync`, and the only switch the chezmoi `run_` entries can see. Unset it inside the sandbox to trial the real sync.

## Pull request history

- An auxiliary branch may have many commits. Keep it linear.
- `dev` receives the auxiliary branch and keeps those commits. Do not squash them into `dev`.
- `main` receives only from `dev`, as one commit, through a merge commit.
- Before that merge, put the new work of `dev` into one commit on a release branch based on `main`.
- Merge that release branch into `main` with `--no-ff`. Do not use GitHub squash merge: it leaves one commit with one parent, and the side tree does not appear.
- Before merging, rebase the branch onto its remote base. Do not merge the base into the branch.
- After a rebase, update the remote branch only with `git push --force-with-lease`.
- If an automated branch cannot be safely rebased, recreate it from its remote base before merging.
- After `main` has the merge commit, update `dev` to that same point.

```text
*    merge commit on main
|\
| *  one commit, the squash of dev
|/
*    main before the merge
```

## Code embedded by the user

This convention applies when Roberto passes you functional code, often from a previous repository, or points at new code or untracked files he just added. Assume that code already works and is ready to integrate. Adapt it with minimal changes. Do not reinvent it or rewrite it. Often a path change is enough.

Keep its design, architecture, visual language, and recognizable behavior.

- When Roberto passes a path and asks to integrate that code, adapt it with minimal changes. Incremental improvements are allowed, but the essence of the implementation must be kept. Integration must not become a rewrite.
- `grill-with-docs <path>` asks to evaluate a refactor of the indicated code through a `grill-me` session. Do not implement it until there is explicit agreement with Roberto on scope, decisions, and validation points.
- Apply improvements incrementally and atomically, preserving the working state first.
- Do not turn an integration into a rewrite without explicit authorization.

### Block-by-block migration workflow

Use this workflow when a block moves into this repository.

Name each repository together with the branch in use. Resolve the real path in the workspace. If the path is not obvious, ask Roberto.

- Destination: `robert-flo/haku`, branches `dev` and `main`.
- Ancestor: `rf-2027/PJ-NIRI-rf-omarchy-workstation`, branch `master`.
- Legacy reference: `haku-os/haku_legacy`, branch `master`.

For each block:

1. Input. Roberto pastes a block of code from the ancestor, or points at one file or section of it.
2. Legacy check. Before implementing, look in the legacy reference for a refactored version of that ancestor code.
3. Base decision. The pasted block is the ancestor. A refactored version in the legacy reference is a base, not a required copy, even when it is newer. Adapt the result to what `haku` is building: keep the best of the ancestor and the best of the legacy reference, with modular code and a clear design. Follow "Chezmoi script design".
4. Adaptation. Apply the migration in the matching folder of `haku`, with the minimum changes required by the current layout and conventions. Work on an isolated branch created with `ravn-wt`.
5. Verification. Follow "Verification". Confirm that no broken references remain to files or scripts that were not migrated.
6. Merge. Open a pull request into `dev`. `main` receives `dev` only as "Pull request history" says, and only when Roberto asks for that merge.
7. Before the first prune, save the current `master` of the ancestor and of the legacy reference on a historical branch, for example `history/pre-migration`. Do not keep editing that branch.
8. Prune the ancestor and the legacy reference only after the migration is confirmed and verified in `haku`. Create a new branch from the current `master`. Do not reuse an old migration branch.
   - If the file was migrated completely, remove it.
   - If only part was migrated, remove only the migrated part and leave the pending part intact.
   - Commit, push, and merge that prune into `master`, so those repositories stay a live inventory of what is still left to migrate, and `haku` becomes the only source of truth.

Never delete code that has not been migrated. Never prune before verifying that the block already works in `haku`.

### Chezmoi script design

Use this design for every script migrated into chezmoi, and for every script that calls those modules. Do not introduce another layout.

Language: bash.

Layout, at the repository root, outside `dotfiles/`:

- `bin/`: thin launchers. A launcher starts the menu or forwards one command. It does not contain the migrated logic.
- `runtime/commands.tsv`: the command catalog. The menu and the launchers read it.
- `runtime/scripts/`: one module per migrated command. The module contains that command's logic.
- `runtime/lib/`: shared functions.
- `runtime/helper/`: shared variables.
- `tests/`: tests. `tests/run.sh` runs them.

`dotfiles/.chezmoiscripts/` contains only thin `run_` entries. Each entry calls one module in `runtime/scripts/`. The folder prefixes set the order chezmoi uses.

Two entries, one runtime:

- The launcher in `bin/` may show the interactive menu built from `runtime/commands.tsv`, and may run one command by name. This entry works without chezmoi.
- `chezmoi apply` runs the `run_` entries. Those entries call the module and finish. They do not show the menu and do not wait for input.

A chezmoi entry locates `runtime/` through `CHEZMOI_SOURCE_DIR`. It does not locate `runtime/` from its own path, because chezmoi runs the entry from a temporary file. `CHEZMOI_SOURCE_DIR` is `dotfiles/`, so the repository root is its parent.

Every entry and every module uses `set -Eeuo pipefail`. If a step fails, abort.

`runtime/` and `tests/` stay outside `dotfiles/`, so chezmoi does not copy them into the home directory.

### Repository assets

- Put repository assets in `assets/` at the repository root.
- Keep `assets/` outside `dotfiles/` and outside `runtime/`.
- Store the public signing key at `assets/keys/omarchy-personal-repo.pub.asc`.
- Read asset paths from `dotfiles/.chezmoidata/pacman-repo.yaml`.
- Keep duo package files, such as forkhub configs and the secrets suite, in their installed packages. Chezmoi orchestrates those installed commands.

### Configuration

- Store editable configuration in `dotfiles/.chezmoidata/`, one file per domain.
- Each file owns one top-level key: its own filename without extension, with `-` written as `_` (for example, `pacman-repo.yaml` owns `pacman_repo`).
- Bash reads configuration through `runtime/lib/config.sh` (`config_get`, `config_path`, `config_array`); chezmoi templates read it through `{{ .<domain>.<key> }}`.
- Values are strings or booleans; write numbers in quotes.
- Never write a literal home directory; `~/` resolves to the invoking user's home.
- `chezmoi` is required to read the configuration.

## Style

These rules apply when you write or modify a shell script. Do not rewrite an existing script only to match the style.

- Use two spaces to indent. Do not use tabs.
- Use bash 5 conditionals: `[[ ]]` for string or file tests, and `(( ))` for numeric tests.
- Inside `[[ ]]`, do not quote variables, but do quote string literals when comparing values (for example, `[[ $branch == "dev" ]]`).
  > This applies only inside `[[ ]]`. Outside `[[ ]]`, in command arguments, always quote the variable. See SC2086 in "ShellCheck and script safety".
- Prefer `(( ))` over numeric operators inside `[[ ]]` (for example, `(( count < 50 ))`, not `[[ $count -lt 50 ]]`).
- Quote strings or paths that contain spaces. Do not escape spaces with a backslash (for example, `"$APP_DIR/Disk Usage.desktop"`).
- Bash scripts use `#!/usr/bin/env bash`. Do not use `#!/usr/bin/env sh` or `#!/bin/bash`.
- **`local` in functions**: every variable in a function is declared with `local`. If the value comes from a command, declare the variable empty first and assign it on another line. Do not use `local var=$(cmd)` on one line, because it hides the command's exit status (SC2155). Correct example:

  ```bash
  local key_id=""
  key_id=$(gpg --list-secret-keys ... || true)
  ```

- **Names**:
  - Variables and functions: `snake_case`.
  - Read-only constants (colors, icons, script configuration): `UPPER_SNAKE_CASE` + `readonly`.
  - Functions: a verb or category prefix based on responsibility, not on the file (for example, `print_*`, `verify_*`, `setup_*`, `configure_*`, `get_*`, `do_*`).

## Error handling

- In scripts with strict error handling (`set -e` / `pipefail`), protect pipelines or command substitutions in assignments that may return a non-zero status (for example, a `grep` with no matches). Add `|| true` or `|| echo ""` so the shell does not exit early.

## ShellCheck and script safety

- **Zero warnings**: every new or modified shell script must pass `shellcheck` with no warnings or errors before commit. The Quality Gate runs `shellcheck` on commit. If the gate is not installed yet, run `shellcheck` yourself.
- **No exclusion list**: every shell file is included (`*.sh` or a shell shebang).
- **Direct check (SC2181/SC2319)**: do not inspect `$?` indirectly (for example, `if [ $? -eq 0 ]`). Check the command directly (for example, `if my_command; then`) or use a tracking variable (`success=0; my_command || success=1; if (( success == 0 )); then`).
- **Quote expansions (SC2086)**: always quote variable expansions when they are command arguments, to avoid splitting (for example, `"$var"`). The exception is inside `[[ ]]`, where the expansion is safe.
- **Parameter expansion (SC2001)**: do not call external tools such as `sed` or `awk` for simple replacements on a variable. Prefer bash parameter expansion (for example, `${var//search/replace}`).
- **False positives**: do not ignore an entire file because of a linter warning. Use `# shellcheck disable=SCxxxx` only on the line where the false positive occurs.

## Quality Gate

### Quality Gate (automatic on commit)

The **Quality Gate** is owned by the **pre-commit** framework, as the sole Git **Entrypoint**. Do not configure a competing `core.hooksPath`. On commit it runs three domains:

| Domain | What it does |
| --- | --- |
| **File Hygiene Gate** | large files, conflict markers, symbolic links, structured files, trailing whitespace, end of file |
| **Doc Quality Gate** | strict documentation profile with framework-managed `markdownlint-cli2` (not Docker) |
| **Shell Quality Gate** | local hook `.git-hooks/ravn-shell-quality`: staged shell only, `shfmt` and then `shellcheck` |

Shell details:

- **shfmt**: fixes in place and stages the file again. Flags: `shfmt -i 2 -sr -kp -ci -w`.
- **shellcheck**: zero warnings. If it fails, it writes a **Shell Failure Report** to `logs/shellcheck-report-<timestamp>.log` in the current worktree. It prints the path. `logs/` is in `.gitignore`.
- If a shell file is partially staged and has unstaged hunks, the direct run rejects it. Under pre-commit, unstaged changes are stashed before the hooks, so formatting does not widen the commit.

### Gate Bootstrap

Configure the local Quality Gate in a clone: check that the tools are on `PATH` and install the Entrypoint.

```bash
make repository-bootstrap
```

Required host tools: `pre-commit`, `shfmt`, `shellcheck`. On Arch, for example: `sudo pacman -S pre-commit shfmt shellcheck`.

Use `make hooks-install` when you only need to refresh the local Entrypoint.

`make repository-bootstrap` installs the local gate. In Template, `CONFIGURE_REMOTE=1` syncs changelog labels and replaces protection of the default branch. In haku that remote part is not included: do not change `main` protection with that command.

### Escape hatches

| Level | Mechanism | Effect |
| --- | --- | --- |
| **Full Gate Bypass** | `git commit --no-verify` | Skips the whole Quality Gate for that commit |
| **Selective Hook Skip** | `SKIP=<hook-id>[,...]` | Skips only the named hooks (for example, `SKIP=ravn-shell-quality`) |

Do not use `SKIP_HOOKS=1`. It is retired and is not part of the contract.

### Manual (whole-repository audit)

To audit the repository beyond staged files, for example before a release:

```bash
# Full check that does not modify files (hygiene + documentation + shell + site tests)
make verify

# Or only the lints that do not modify files:
make lint

# Or every pre-commit hook across the repository:
pre-commit run --all-files

# Or apply the formatting rules:
make format
```

## Worktree workflow (development)

To isolate each task and avoid losing uncommitted changes:

- Bare clones are created with `ravn-wt clone`. On the PC, they live in `/z-home-repos/.bare/<repo>.git`.
- Development worktrees live in `/z-home-repos/repos/<repo>/<branch>`.
- Directories under `/z/` are read-only master clones. Do not develop there.

- **Isolated development**: all active work happens in a worktree created with `ravn-wt`. Do not use a shared clone or `git worktree add` by hand.
- **Do not modify the master clone**: do not develop or commit inside the read-only clones under `/z/`.

- **Helpers**:
  - **Required**: use `ravn-wt create` for general feature or chore branches.
  - **Required**: use `ravn-wt issue <issue> <slug>` for issues tracked on GitHub. Pass `-B <base>` when the base is not `origin/HEAD`. The default base is `origin/HEAD`.
  - Do not create worktrees with raw `git worktree` or another improvised procedure.
  - **Required**: use `ravn-wt clone` to create the bare repository. Do not create it with raw `git` commands.

- **Required base preflight**: before creating a normal feature or chore branch from `dev`, run `git fetch origin --prune` and check `git merge-base --is-ancestor origin/main origin/dev`. If it exits 0, the published history is already in `dev`. If it fails, update `dev` with `git merge --ff-only origin/main` from a clean `dev` worktree, then push `dev`, fetch again, and repeat the check. That advances the branch without creating a direct commit or a merge commit. If the fast-forward is not possible, do not force it and do not start new work from there: use an isolated sync branch and a pull request to resolve the divergence. This keeps features from missing what is already published.

### Cleanup after completing an issue

When an issue merges successfully into the base branch its worktree was created from, verify that the issue is closed. Then delete the merged local and remote branch, and delete the issue's local worktree, unless Roberto says otherwise. Do not delete `dev`, `main`, the active base branch, its worktree, or a branch that was not merged. Do not clean up after a failed, partial, or unverified merge.

## Branching and release policy

The canonical branch and pull request policy is `RELEASE_POLICY.md`. All changes are created on temporary branches, inside isolated worktrees. These rules are non-negotiable.

- **Temporary branches**: create each change on its own branch with `ravn-wt create`, or with `ravn-wt issue <issue> <slug>` when the work is a GitHub issue. Push it to the remote and open a pull request into `dev`.
- **`dev`**: receives the auxiliary branch and keeps its commits. Open the auxiliary pull request into `dev`.
- **`main`**: the published branch. It never receives direct commits. It receives only `dev`, as one commit, through a merge commit. See "Pull request history".
- **Merge**: follow "Pull request history".

> [!WARNING]
> This policy is enforced only by convention, not by a tool. The Quality Gate checks format and lint, but it does not block direct commits to `main`. Until branch protection exists, follow it as if it were blocked.
>
> [!TIP]
> For GitHub operations (issues, pull requests, releases, repository metadata), prefer `gh`. Do not use `gh repo sync`: it can overwrite local changes and skip worktree isolation. To update a branch, use `git fetch` and `git rebase`.

## Task planning and skills workflow (Matt Pocock)

This repository uses [Matt Pocock's engineering skills](https://github.com/mattpocock/skills) to plan and review work. `/setup-matt-pocock-skills` configures the issue tracker and the triage vocabulary, which live in `docs/agents/issue-tracker.md` and `docs/agents/triage-labels.md`.

> [!NOTE]
> If you are unsure which skill fits, run `/ask-matt`. It is the router over the installed skills.

### Session start

Every session starts with `/ro-restate-goals`, before classifying the task or choosing a path. Restate the goal and the problem, then wait for Roberto's OK. Do not start the chain in the same reply.

### Task sizing (before choosing a path)

> This classification is a local convention. It does not come from the Matt Pocock skills repo, which splits by single session or multiple sessions, not by trivial or engineering. It is layered on the official flow below; it does not replace it. Do not confuse it with `/triage`: `/triage` moves incoming issues or pull requests through a state machine. It does not size a task you are about to start.

1. **Trivial or administrative tasks**: simple configuration changes (for example, `.gitignore`), documentation typo fixes, or minor dependency bumps.
   - **Fast track**: go straight to `/implement`. `/implement` already runs `/code-review`. Do not run `/code-review` again after it.
2. **Engineering tasks**: anything that alters, adds, or removes behavior of the site, the vault, the Worker, the dotfiles, or the architecture.
   - **Full pipeline**: run the 5-step chain below, in order, without exceptions.

> [!IMPORTANT]
> **Classify out loud. Do not decide silently.** `/grill-with-docs` has `disable-model-invocation: true` on purpose: Matt Pocock reserved the decision to start an interview for the person, not the agent. Silently classifying a task as trivial and jumping to `/implement` overrides that decision. Instead:
>
> 1. Classify the task with the criteria above.
> 2. **State the classification and the path before writing code, then wait for Roberto to invoke that skill.** For example: _"Classifying this as trivial. The path is `/implement`. Invoke it if you agree, or say if you would rather start with `/grill-with-docs`."_ This gives Roberto a cheap veto before work begins, not after.
> 3. **When in doubt, use the full pipeline**, not the shortcut. The fast track is for genuinely clear, low-risk changes. If there is design or domain ambiguity, that ambiguity is exactly what `/grill-with-docs` exists to resolve.

### The main build chain

```txt
/ro-restate-goals → /grill-with-docs → /to-spec → /to-tickets → /implement-spec
```

This is the official main flow of the Matt Pocock skills (per `ask-matt`'s routing logic). `/grill-with-docs`, `/to-spec`, `/to-tickets`, `/implement`, `/implement-spec`, and `/triage` have `disable-model-invocation: true`: Roberto invokes them. The agent does not start the next one on its own. `/ro-restate-goals` is not user-invoked only: every session starts with it, and it waits for Roberto's OK. `/code-review` is model-invoked, and `/implement` and `/implement-spec` already call it.

| Step | Command            | Purpose                                                                                                                                    | Exit gate                                           |
| :--: | :----------------- | :----------------------------------------------------------------------------------------------------------------------------------------- | :-------------------------------------------------- |
|  1   | `/grill-with-docs` | A relentless interview to sharpen a plan or design. It writes resolved terms to `GLOSSARY.md` and hard decisions as ADRs.                    | Design ambiguities resolved; glossary and ADRs updated. |
|  2   | `/to-spec`         | Synthesizes the current conversation into a spec (no re-interviewing) and publishes it to the issue tracker with the `ready-for-agent` label. | Spec published to the tracker.                      |
|  3   | `/to-tickets`      | Breaks the spec or conversation into tracer-bullet tickets, each declaring its blocking edges, and publishes them to the tracker.            | Atomic ticket set with blocking edges published.    |
|  4   | `/implement-spec`  | Implements a complete spec and its tickets, then runs `/code-review` once on the integration branch. `/implement` stays for a trivial task, which has no spec, and it also runs `/code-review` itself. | Working code, passing tests, and that one review. Do not run `/code-review` again. |

> [!IMPORTANT]
> **Standard review framing**: every invocation of `/code-review` in this repository must be framed with this literal instruction:
>
> ```text
> Review this repository as if you are blocking or approving a production PR.
> ```
>
> This framing is mandatory and non-negotiable. It produces a stricter, higher-signal review than a neutral "review this" prompt, and it is the framing used everywhere `/code-review` is invoked in this repo, including the review that `/implement` and `/implement-spec` run themselves.
>
> [!NOTE]
> **Context hygiene** (per `ask-matt`): keep steps 1–3 in one unbroken context window. Do not `/compact` or clear context until after `/to-tickets`, so the interview, the spec, and the tickets build on the same reasoning. After `/to-tickets`, `/implement-spec` implements the complete spec and starts its implementer subagents with a fresh context. `/implement` stays for a trivial task. If a session approaches the model's effective reasoning window before `/to-tickets` is done, use `/handoff` rather than pushing on with degraded context.

### Decision tree

```txt
                              New request
                                   │
                                   ▼
                         /ro-restate-goals
                     (restate the goal and the
                      problem, then wait for OK)
                                   │
                                   ▼
                    Classify: trivial or engineering?
                    (see "Task sizing" criteria)
                                   │
              ┌────────────────────┴────────────────────┐
              ▼                                          ▼
          TRIVIAL                                   ENGINEERING
              │                                          │
              ▼                                          ▼
   State classification +                     State classification +
   path out loud. Give Roberto                path out loud. Give Roberto
   a cheap veto before                        a cheap veto before
   starting.                                  starting.
              │                                          │
              │ (no objection)                           │ (no objection)
              ▼                                          ▼
        /implement                              /grill-with-docs
   (/implement already                                   │
    runs /code-review)                                   │
              │                                          │
              │                            ┌─────────────┴─────────────┐
              │                            ▼                           │
              │                   Design ambiguity                     │
              │                   still unresolved?                    │
              │                            │                           │
              │                    YES ────┘                          NO
              │                     │                                  │
              │              Keep grilling                             ▼
              │              (same context                        /to-spec
              │               window;                                  │
              │               no /compact yet)                         ▼
              │                                                   /to-tickets
              │                                                        │
              │                                                        ▼
              │                                                 /implement-spec
              │                                          (complete spec and tickets)
              │                                                        │
              │                                          (/implement-spec already
              │                                           runs /code-review once)
              └────────────────────┬───────────────────────────────────┘
                                   ▼
                       Commit → push → open a PR
                    (never direct commits; see
                     "Branching and release policy")
```

### On-ramps

- **Incoming bugs or requests you did not create** → `/triage` first (moves them through categorize → verify → grill → agent-ready brief). Because the request is external, it then goes through the full engineering flow: `/grill-with-docs` → `/to-spec` → `/to-tickets` → `/implement-spec`. Do not send it straight to `/implement`. Tickets that `/to-tickets` already produced are already agent-ready: do not re-triage them.
- **A hard, resistant bug** (intermittent, or regressed between known-good states) → `/diagnosing-bugs`, instead of guessing.

### Strict operational rules and anti-rationalization

- **No parallel paths**: the Matt Pocock skills chain is not a suggestion or one option among several. It is _the_ workflow for this repository. The agent must not invent, improvise, or substitute its own ad-hoc planning process (its own informal "let me think through this" sequence, a custom checklist, a different ordering of steps) in place of `/ro-restate-goals → /grill-with-docs → /to-spec → /to-tickets → /implement-spec`. If the task is an engineering task, the path is already decided: follow it, and wait for Roberto to invoke each user-invoked skill. Do not design an alternative.
- **User invocation**: per `ask-matt` and the skill files, Roberto invokes `/grill-with-docs`, `/to-spec`, `/to-tickets`, `/implement`, `/implement-spec`, and `/triage`. The agent does not treat the chain as already invoked when work begins, and it does not start the next user-invoked skill by itself. After `/ro-restate-goals` gets Roberto's OK, wait for him to invoke the next skill.
- **Absolute sequentiality**: every session starts with `/ro-restate-goals`. If there is a spec, there must be `/to-tickets`. Never go from `/to-spec` to implementation without `/to-tickets`. Use `/implement-spec` for a complete spec. `/implement` is for a trivial task.
- **One `/code-review`**: `/implement` and `/implement-spec` already call `/code-review`. Do not run `/code-review` again after either skill finishes. A second review spends quota on the same diff.
- **No skipping under pressure**: time pressure, an urgent tone from the user, a "just do it quickly," or the agent's own confidence that it "already understands the task" are not valid reasons to bypass a step. If a step feels unnecessary, that feeling is itself the signal to check with the user (per "Task sizing"), rather than to quietly skip it.
- **Verification is non-negotiable**: do not claim a task is complete based on intuition. The exit gates of `/implement`, `/implement-spec`, and `/code-review` require deterministic proof. Follow "Verification".
- **The Socratic mandate**: during `/grill-with-docs`, do not be agreeable. Actively find flaws, missing requirements, and architectural conflicts _before_ a single line of production code is written.

### How this fits with haku's own workflow

`/implement-spec` (step 4), and `/implement` for a trivial task, are carried out with "Task execution workflow" below.

## Task execution workflow

> [!IMPORTANT]
> **Mandatory and non-negotiable**: for engineering tasks (see "Task planning and skills workflow" § Task sizing), these phases describe what happens during and around `/implement-spec`. For a trivial task, they describe what happens during and around `/implement`. Whenever a new task or feature is requested, the agent must execute these phases in strict sequence. No phase may be skipped. Each phase cross-references the governing section that defines its rules: do not restate or bypass those rules.

### Phase 1 — Environment and task setup

1. **Create an isolated worktree** when the user activates `/implement-spec`, or `/implement` for a trivial task.
   - If the work is a GitHub issue, use `ravn-wt issue <issue> <slug>`. Pass `-B <base>` with the branch being developed at that moment. The default base of `ravn-wt issue` is `origin/HEAD`, so do not let it start from `main` or `dev` automatically when that is not the branch being developed.
   - If there is no GitHub issue, use `ravn-wt create`, with `-B <base>` set to the branch being developed.
   - Do not replace `ravn-wt issue` or `ravn-wt create` with a raw `git worktree` command or an absolute path to the helper.
   - Record the base branch before implementation begins. That exact branch is the merge target later.
   - Do not implement or commit the issue directly in the base worktree.
2. **Choose the implementation approach** for the requested task. Change only what is needed, in the folder that corresponds: `website/` for the site, the Worker, and the build; `vault/` for content; `dotfiles/` for chezmoi; `tui/` for the TUI. If Roberto passed functional code, adapt it with minimal changes (see "Code embedded by the user").
   Done when: the worktree was created with `ravn-wt`, the base branch is recorded, and the folder for the change is named.

### Phase 2 — Content and configuration

1. **Update the files for the change** in `website/`, `vault/`, `dotfiles/`, or `tui/`, according to the task. Make site edits in `website/` of this repository. Do not edit the site in `rf-2027/haku-fo_daybook-vault`.
   Done when: the requested files are updated in that folder.

### Phase 3 — Testing and validation

1. **Follow "Verification".** The commit already runs `shfmt` and `shellcheck` on shell scripts.
2. Iterate until the change is confirmed and meets what Roberto asked for.
   Done when: "Verification" has passed for this change.

### Phase 4 — Merge, cleanup, and handoff

1. **Do not run `/code-review` again.** `/implement` and `/implement-spec` already ran it. Use that review, with the standard review framing (see "Task planning and skills workflow" § The main build chain). Resolve any Blocker or Major findings before proceeding.
2. **Commit, push, and open a pull request** from the task's remote branch (see "Branching and release policy"). Do not make direct commits to `main`. An auxiliary pull request targets `dev`. `main` receives `dev` as described in "Pull request history".
3. **Synchronize the base worktree** after the pull request merges, then verify the merged result and its clean status.
4. **Clean up only after the merge is confirmed.** Follow "Cleanup after completing an issue".
5. **Give Roberto the manual validation instructions before proposing the next issue.** Explain the file path and the preview link. If there was a deploy, the last link is production. Then report that the base branch is ready for the next issue. Do not silently start the next issue in the same handoff.
   Done when: the pull request into `dev` is open, Blocker and Major findings are resolved, and Roberto has the validation instructions. After the merge, done when the base worktree is synchronized and the cleanup in "Cleanup after completing an issue" is finished.

## Git

- Do not push to `main`.
- After a rebase, update the remote branch as "Pull request history" says.
- Delete merged branches as "Cleanup after completing an issue" says.
