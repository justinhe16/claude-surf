---
name: surf-shower
description: Rinse off after a Surf run. Verifies a ticket's PR actually merged, fast-forwards main, removes the worktree, deletes the branch locally and on origin, prunes stale remote refs, and moves the Linear ticket to Done. The natural follow-on to /robot-surf-fan once its PRs have landed. Usage: /surf-shower [TICKET-ID | branch | worktree-path] [--dry-run] [--yes] [--keep-worktree] [--keep-remote] [--no-linear]
allowed-tools: Bash, Read, Glob
---

# Surf Shower — post-merge cleanup

Cleans up what a Surf run leaves behind. For every candidate:

1. Confirm the branch is genuinely merged.
2. Fast-forward `main` in the main checkout.
3. Remove the worktree.
4. Delete the branch locally, on `origin`, and prune stale remote-tracking refs.
5. Move the Linear ticket to Done.

Every step is destructive or outward-facing, so the run is gated on **one explicit
confirmation of a printed plan**.

## Usage

```
/surf-shower                         # every merged Surf worktree of the current repo
/surf-shower ENG-123                 # one ticket
/surf-shower ENG-123,ENG-124         # an explicit set
/surf-shower ENG-123-add-auth        # by branch name
/surf-shower ~/Projects/repo-ENG-123 # by worktree path
```

| Flag | Effect |
|---|---|
| `--dry-run` | Print the plan and stop. Changes nothing, locally or remotely. |
| `--yes` | Skip the confirmation prompt. Only when the user already authorized this run. |
| `--keep-worktree` | Leave the worktree in place; still updates main and Linear. |
| `--keep-remote` | Do not delete the `origin` branch; still prunes stale local refs. |
| `--no-linear` | Do not touch Linear. |

## Guardrails

- **Never delete anything that is not provably merged.** A candidate qualifies only when its
  PR reports `MERGED`, or its tip is an ancestor of the updated primary branch, or
  `git cherry` shows every commit already applied upstream. Anything else is reported and
  skipped.
- Skip any worktree with uncommitted changes, untracked files other than Surf metadata, or
  commits not on `origin`. Report the path; never force.
- Delete branches with `git branch -d`. Use `-D` only for a squash-merged branch that passed
  the merge check, and say so in the report.
- Never touch the primary branch itself, a branch checked out in the main checkout, or a
  worktree whose metadata names no Surf origin unless the user named it explicitly.
- Advance the primary branch only by fast-forward. Never reset, rebase, or force-push.
- Validate inputs: ticket IDs match `[A-Z][A-Z0-9]*-[0-9]+`, branch names use only
  `[A-Za-z0-9._/-]` and do not start with `-`, paths must resolve to a worktree Git tracks.
  Pass every value as a separate quoted argument; never interpolate one into a compound
  shell string.
- Stop on a candidate's first failure, report it, and continue with the remaining ones.

## Step 0: Parse arguments

Targets may be ticket IDs, comma- or space-separated lists, branch names, or worktree paths.
No target means "every merged Surf worktree of the current repository". Report a rejected
value and stop rather than guessing at it.

## Step 1: Locate the main checkout

```bash
git rev-parse --show-toplevel
git rev-parse --git-common-dir   # ends in the main checkout's .git when run from a worktree
```

Derive `MAIN_REPO_DIR` from the common dir so the skill behaves the same whether it is run
from the main checkout or from inside a Surf worktree. Resolve the primary branch:

```bash
git -C "$MAIN_REPO_DIR" symbolic-ref --quiet --short refs/remotes/origin/HEAD | sed 's#^origin/##'
```

Fall back to `main`, then `master`, verifying the ref exists. Refuse to run if the resolved
primary branch is missing on `origin`.

## Step 2: Refresh remote state

```bash
git -C "$MAIN_REPO_DIR" fetch --prune origin
```

The only step that runs before confirmation — read-only apart from pruning remote-tracking
refs for branches `origin` no longer has.

## Step 3: Build the candidate list

```bash
git -C "$MAIN_REPO_DIR" worktree list --porcelain
```

For each worktree other than the main checkout, read `.claude-surf-meta.json` for `origin`,
`ticketId`, and `branchName`. A worktree with no metadata is a candidate only when the user
named it explicitly.

Match targets in this order: metadata `ticketId`; exact branch name; branch prefixed with the
ticket ID; worktree path. A target matching nothing is reported as unmatched — no fuzzy
fallback.

A target may name a ticket whose worktree is already gone: keep it as a branch-and-Linear
candidate when the local or remote branch still exists.

## Step 4: Verify each candidate is merged

Primary evidence is the PR:

```bash
gh pr list --head "$BRANCH" --state all --json number,state,url,mergedAt,mergeCommit --limit 5
```

Accept `state == "MERGED"`; record the PR number, URL, and merge commit. Without `gh`, or
with no PR found, fall back to Git:

```bash
git -C "$MAIN_REPO_DIR" merge-base --is-ancestor "$BRANCH" "origin/$PRIMARY"   # merge commit
git -C "$MAIN_REPO_DIR" cherry "origin/$PRIMARY" "$BRANCH"                     # squash / rebase
```

`git cherry` output with no `+` lines means every commit is already upstream. Anything else
is unmerged: report the state (`OPEN` PR, `CLOSED` unmerged, no PR, commits not upstream)
and skip the candidate.

## Step 5: Verify each worktree is safe to remove

```bash
git -C "$WORKTREE" status --porcelain
git -C "$WORKTREE" log --oneline "origin/$BRANCH..$BRANCH"   # when the remote branch exists
```

Skip and report on uncommitted or untracked files — other than `.claude-surf-meta.json` and
`.claude-surf-status.json` — or on local commits missing from `origin`. Give the path so the user can inspect it; do not offer a force flag.

## Step 6: Confirm the plan

Print one block per candidate and ask once. Under `--dry-run`, print and stop. Under
`--yes`, print and proceed.

```
Surf shower plan — 2 candidates, 1 skipped

ENG-123  ENG-123-add-user-auth
  PR #42 MERGED (squash)                    https://github.com/org/repo/pull/42
  fast-forward main                          3 commits behind origin/main
  remove worktree                            ~/Projects/repo-ENG-123-add-user-auth
  delete branch                              local (-D, squash-merged), origin (still present)
  Linear                                     In Review → Done

ENG-124  ENG-124-token-refresh
  PR #43 MERGED (merge commit)              https://github.com/org/repo/pull/43
  remove worktree                            ~/Projects/repo-ENG-124-token-refresh
  delete branch                              local (-d), origin already deleted
  Linear                                     already Done — no change

Skipped
  ENG-125  PR #44 is OPEN — nothing deleted

Proceed? This deletes branches on origin and updates Linear.
```

## Step 7: Fast-forward the primary branch

Once, before per-candidate work, in the main checkout:

```bash
git -C "$MAIN_REPO_DIR" rev-parse --abbrev-ref HEAD
```

- On the primary branch, clean tree: `git -C "$MAIN_REPO_DIR" pull --ff-only origin "$PRIMARY"`.
- On the primary branch, dirty tree: skip and report. Do not stash.
- On another branch: update the ref without touching the working tree with
  `git -C "$MAIN_REPO_DIR" fetch origin "$PRIMARY:$PRIMARY"`, and report that the checkout
  still has the other branch out.

A non-fast-forward failure means the local primary branch diverged. Report it and continue —
branch deletion relies on `origin/$PRIMARY`, which Step 2 refreshed.

## Step 8: Per candidate — worktree, branches, refs

Order matters: Git refuses to delete a branch checked out in a worktree.

```bash
git -C "$MAIN_REPO_DIR" worktree remove "$WORKTREE"      # no --force
git -C "$MAIN_REPO_DIR" worktree prune
git -C "$MAIN_REPO_DIR" branch -d "$BRANCH"              # -D only for a verified squash-merge
git ls-remote --exit-code --heads origin "$BRANCH"       # skip the delete when absent
git -C "$MAIN_REPO_DIR" push origin --delete "$BRANCH"
git -C "$MAIN_REPO_DIR" fetch --prune origin
```

With `--keep-worktree`, skip the removal and the local branch delete — the branch is still
checked out there. With `--keep-remote`, skip the `push --delete`.

Report failures instead of retrying: a failed worktree removal leaves the branch alone, and a
failed remote delete usually means the PR merge already removed it, which the `ls-remote`
check should have caught.

## Step 9: Move the Linear ticket to Done

Skip with `--no-linear`, when the candidate has no ticket ID, or when the Linear MCP server
is unavailable — report it as a manual follow-up rather than failing the cleanup.

Otherwise, through the Linear MCP tools available in the session:

1. Fetch the issue; read its current status and team.
2. List the team's statuses. Choose the status whose type is `completed`, preferring one
   named `Done` when the team has several.
3. Skip issues already in a completed status.
4. Update the issue's state and record the transition for the report.

Report a permission or transition failure per ticket and continue with the others.

## Step 10: Report

```
Surf shower complete — 2 cleaned, 1 skipped

ENG-123  main fast-forwarded (3 commits) · worktree removed · branch deleted (local + origin)
         · Linear In Review → Done · PR #42
ENG-124  worktree removed · branch deleted (local; origin already gone)
         · Linear already Done · PR #43

Skipped
  ENG-125  PR #44 is OPEN — worktree and branches untouched
           Re-run once merged: /surf-shower ENG-125

Main checkout: ~/dev/repo on main, up to date with origin/main
```

Mention anything left for the user: a diverged primary branch, a dirty worktree, a Linear
ticket needing a manual move.

## Notes

- Idempotent: re-running on an already-cleaned ticket reports "nothing to do" rather than
  failing.
- Pairs with `/robot-surf-fan`, whose optional cleanup step is easy to skip. After a fan run
  lands its PRs, `/surf-shower` with no arguments cleans up the whole wave.
- Runs in the current terminal/agent. No worktree of its own, no subagents.
- The Claude Surf desktop app stops listing a ticket once its worktree is gone — the intended
  end state.
