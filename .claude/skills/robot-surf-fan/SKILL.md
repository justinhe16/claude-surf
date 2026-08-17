---
name: robot-surf-fan
description: Wave-based autonomous fan-out of /robot-surf across a dependency graph of Linear tickets. Reads blockedBy/blocks relations, topologically sorts the tickets into waves, fans out one fresh-context robot-surf agent per ticket in a wave (in parallel), gates on green CI + code review, auto-merges, pulls main between waves, and respects "do not run alongside" constraints. The natural follow-on to /linear-surf. Usage: /robot-surf-fan <parent-ticket-id | TEAM-1,TEAM-2,...> [--no-merge] [--max-parallel N] [--dry-run]
---

# Robot Surf Fan — autonomous, wave-based fan-out of /robot-surf

Takes a set of related Linear tickets (typically the per-area tickets a `/linear-surf`
session just produced under one parent epic) and drives them all to merged PRs in
**dependency order**, automatically:

1. Resolves the ticket set and fetches each ticket's blocking relations + status.
2. Computes **waves** via topological sort of the `blockedBy`/`blocks` graph.
3. For each wave, **moves its tickets to In Progress in Linear**, then
   **fans out one fresh-context `robot-surf` agent per ticket**, in
   parallel (capped), each driving its ticket to a review-ready PR.
4. **Gates** each PR on green CI + code-review approval + clean mergeability, then
   **auto-merges** it (sequentially within a wave; rebases later PRs when an earlier
   merge conflicts).
5. **Pulls `main`** between waves so each wave branches from the updated base.
6. Repeats until every ticket is merged, then reports.

This is the orchestration layer above `/robot-surf` (single ticket). You — the agent
that invokes this skill — are the **fan orchestrator**: you spawn the per-ticket
agents, merge their PRs, and keep `main` moving. You do NOT implement tickets
yourself.

> **Why fresh-context agents?** Each ticket gets its own agent with a clean context
> window so it isn't polluted by the others' file reads/plans. Spawn them as **new
> agents** (the general-purpose / `claude` agent type), NOT forks of yourself.

## Usage

```
/robot-surf-fan <parent-ticket-id>                 # implement all sub-issues of an epic
/robot-surf-fan TEAM-48,TEAM-49,TEAM-50,TEAM-51    # implement an explicit set
/robot-surf-fan <parent-ticket-id> --dry-run       # print the wave plan, spawn nothing
/robot-surf-fan <parent-ticket-id> --no-merge      # open all PRs, let a human merge
/robot-surf-fan <parent-ticket-id> --max-parallel 2
```

**Flags:**
- `--dry-run` — resolve tickets, compute and print the wave plan, then stop. Spawn nothing.
- `--no-merge` — drive every ticket to a review-ready PR but never merge; report the PR
  list at the end for a human to merge. (Waves still serialize: a later wave can only
  start once its blockers are merged, so `--no-merge` effectively runs only the first
  ready wave unless blockers are already merged.)
- `--max-parallel N` — cap concurrent per-ticket agents per wave (default **3**).
- `--auto-merge` — explicit opt-in to auto-merge (this is the **default**; the flag exists
  for symmetry / clarity in saved invocations).

## Instructions

### Step 0: Validate input & parse flags

Parse the argument string into: the ticket selector (first non-flag token) and the flags.

**If no selector is provided:**
```
Error: A ticket selector is required.

Usage: /robot-surf-fan <parent-ticket-id | TEAM-1,TEAM-2,...> [--no-merge] [--max-parallel N] [--dry-run]

Examples:
  /robot-surf-fan ENG-100                 # all sub-issues of epic ENG-100
  /robot-surf-fan ENG-101,ENG-102,ENG-103 # an explicit set
```
Stop.

Set defaults: `MAX_PARALLEL=3`, `AUTO_MERGE=true` (false if `--no-merge`), `DRY_RUN=false`.

### Step 1: Confirm prerequisites (once)

Verify, from the repo you'll be merging into (the current working repo):
- It's a git repo with a GitHub `origin` remote (`git remote -v`).
- `gh auth status` succeeds.
- Linear is reachable (Linear MCP tools available, or `LINEAR_API_KEY` set).
- There is a CI workflow that runs on PRs (so "green CI" means something). If there is
  no CI, note it — gating will rely on the per-ticket agent's local lint/build/test only.

If any are missing, report exactly what's missing (point at `/prep-surf`) and stop.

### Step 2: Resolve the ticket set

Determine the set of tickets to implement:

- **Explicit list** (selector contains commas, or multiple IDs): use those IDs verbatim.
- **Single ID**: fetch it. If it has sub-issues (children), treat it as a **parent epic**
  and the ticket set = its children. If it has no children, the set is just that one
  ticket (degenerate fan-out = a single `/robot-surf`).

Use the Linear MCP server. To enumerate children of a parent, list issues filtered by
that parent (e.g. `mcp__linear__list_issues` with the parent filter); if the MCP build
exposes children directly on the parent, use that. Fall back to the Linear API/CLI if
MCP is unavailable (mirror `/robot-surf` Step 1's fetch options).

For **each** ticket in the set, fetch full detail **with relations** (e.g.
`mcp__linear__get_issue` with `includeRelations: true`) and capture:
- `id`, `title`, `description`, `status` / `statusType`, `gitBranchName`, `url`
- `relations.blockedBy[]` and `relations.blocks[]` (other ticket IDs)
- `parentId`

### Step 3: Prune & classify

- **Drop tickets that are already done.** If `statusType` is `completed`/`canceled`, or a
  merged PR already exists for its branch (`gh pr list --state merged --search "<ID>"`),
  exclude it from the work set but REMEMBER it as **satisfied** (so it counts as a
  satisfied blocker for others). Log what you skipped and why.
- **External blockers:** a `blockedBy` entry that is neither in the work set nor already
  satisfied is an **open external blocker**. A ticket with an open external blocker is
  **not runnable** — list it under "Blocked (won't run)" with the blocker ID, and exclude
  it from waves. (Do not silently skip; surface it.)
- **"Do not run alongside" constraints:** scan each ticket's description for phrases like
  "do not run alongside", "should NOT run in parallel", "don't run in parallel with",
  "both touch all", referencing another ticket in the set. Record these as
  **mutual-exclusion pairs**. (These are soft, human-authored hints — when in doubt,
  prefer serializing the pair over racing them. If a pair is ambiguous, ask the user.)

### Step 4: Compute waves (topological sort)

Build the dependency graph over the **work set** using `blockedBy` (edges point from
blocker → blocked). Then:

```
satisfied = { all skipped/merged tickets }    # from Step 3
remaining = work set
waves = []
while remaining is non-empty:
    ready = tickets in `remaining` whose blockedBy are all in `satisfied`
    if ready is empty:
        # cycle or unresolved blocker
        report the offending tickets + their unmet blockers, and stop
    # apply mutual-exclusion: if two tickets in `ready` are a no-parallel pair,
    # keep one in this wave and defer the other to the next wave (deterministic:
    # keep the one with fewer downstream `blocks`, defer the other).
    wave = ready minus deferred-by-exclusion
    waves.append(wave)
    move `wave` from `remaining` to a pending-merge set;
    # NOTE: a ticket only becomes `satisfied` once its PR is MERGED (Step 6),
    # not when it's added to a wave — so the next wave's readiness is computed
    # after the current wave fully merges.
```

Print the plan clearly, e.g.:

```
Wave plan for <selector> (auto-merge: on, max-parallel: 3)
  Already done (satisfied blockers): TEAM-48
  Wave 1: TEAM-50
  Wave 2: TEAM-51, TEAM-49        (parallel)
  Wave 3: TEAM-52                  (blocked by 49 + 51; also no-parallel with 51)
  Blocked (won't run): <none>
```

**If `--dry-run`:** stop here. Do not spawn anything.

Also create a task list (TaskCreate) — one task per wave plus a per-ticket subtask — so
progress is visible.

### Step 5: Run each wave

For each wave in order:

**5a. Ensure `main` is current.** In the target repo: `git fetch origin && git checkout
main && git pull --ff-only origin main`. Every per-ticket worktree this wave will branch
from this updated `main`.

**5a-bis. Move the wave's tickets to In Progress.** You (the fan orchestrator) own Linear
here — the per-ticket agents are deliberately given everything they need up front so they
never have to reach Linear. For each ticket in the wave:

- List the issue statuses for that ticket's team and pick the status whose type is
  `started` (usually "In Progress"; if several are `started`, prefer the one named
  "In Progress", else the first in team order).
- Update the issue to that status. Skip tickets already in a `started` status.
- If a status update fails, log
  `Warning: Could not move <ID> to In Progress (<reason>)` and continue — Linear
  bookkeeping must never block or delay a wave.

Report the transitions in the wave header, e.g. `Linear: TEAM-49, TEAM-51 → In Progress`.
Leave every later transition (In Review, Done) to the human, as in Step 7.

**5b. Fan out.** Spawn **one fresh agent per ticket** in the wave (the general-purpose /
`claude` agent type — NOT a fork), up to `MAX_PARALLEL` at a time; queue the rest and
launch them as slots free. Send the parallel batch in a single message (multiple Agent
tool calls) so they truly run concurrently.

Give each agent this prompt (fill in the ticket specifics — title, description, branch
name, Linear URL — so it doesn't depend on Linear being reachable in its context):

> You are running the autonomous **robot-surf** workflow for Linear ticket **<ID>**,
> end-to-end, in your own fresh context. Drive it to a **review-ready PR**, then STOP and
> report back. **Do NOT merge the PR. Do NOT run any long human-review polling loop.**
>
> Ticket: <title>
> Linear URL: <url>
> Branch to use: <gitBranchName>
> Description:
> <full description>
>
> Critical context:
> - Target repo: <abs path to the main checkout>. Do NOT modify the main checkout or the
>   `main` branch — only your own worktree.
> - This ticket has already been moved to **In Progress** in Linear by the orchestrator.
>   Do not update Linear yourself — you have every ticket detail you need above.
> - `main` HEAD already includes these just-merged sibling tickets you build on: <list of
>   already-merged tickets in this run + a one-line note of what each added>. Reuse their
>   work; don't redo it. Read CLAUDE.md / AGENTS.md / ARCHITECTURE.md and mirror existing
>   patterns.
>
> Workflow:
> 1. Create your worktree from latest main:
>    `cd <repo> && git fetch origin && git worktree add -b <gitBranchName> <repo>-<short-id> origin/main`
>    then install deps in the worktree (worktrees don't share node_modules / venvs).
> 2. Assess complexity (staff-engineer-planner). If COMPLEX, plan (Plan agent; retry once
>    on transient API errors, else synthesize the plan yourself).
> 3. Implement (software-engineer). Match repo conventions; run the project's own quality
>    gates (lint/format/typecheck/build + tests) until clean; no type-escape hatches.
>    Commit the lockfile if deps changed (CI often runs a frozen install).
> 4. Commit (end the message with the repo's required co-author trailer), push, open a PR
>    (title `<ID>: <title>`, base main, include the Linear URL, standard footer).
> 5. Watch CI until green (`gh pr checks <n> --watch`); fix and push until green; confirm
>    `gh pr view <n> --json mergeable,mergeStateStatus` is MERGEABLE/CLEAN.
> 6. Run the code-reviewer agent; address real blockers (push, re-green, re-review; max 2
>    iterations); leave non-blocking nits as notes.
> 7. STOP and report: PR URL + number, final CI + mergeable status, code-review verdict +
>    outstanding notes, and a concise implementation summary. Do NOT merge.
>
> Write `.claude-surf-status.json` / `.claude-surf-meta.json` in your worktree (origin
> "robot-surf-fan") as `/robot-surf` does, so the dashboard shows your progress.

**5c. Handle agents that pause on CI.** A per-ticket agent may "come to rest" while
waiting on CI before it runs code review. If one reports it's waiting on CI, check the PR
yourself (`gh pr checks <n>`); once green, **resume that agent** (SendMessage with its
agentId) telling it to run the code-reviewer and report — don't let it stall the wave.

### Step 6: Gate & merge each wave

As each per-ticket agent reports a review-ready PR:

**6a. Verify the gate** (do not trust the agent's word — check directly):
- `gh pr checks <n>` → all required checks pass.
- `gh pr view <n> --json mergeable,mergeStateStatus,reviewDecision` → `MERGEABLE` /
  `CLEAN`, and code review is APPROVED (or approved-as-comment, since GitHub blocks
  self-approval by the same account — accept the code-reviewer's posted verdict).
- If the code-reviewer found an unresolved **blocker**, the ticket isn't done: send the
  agent back to fix it (or spawn a software-engineer), re-green CI, re-verify. Max 2
  fix rounds, then surface it and move on without merging that ticket.

**6b. If `--no-merge`:** skip merging; just collect the PR. (The wave can't truly
"complete" for dependency purposes, so downstream waves that depend on it won't start —
note this in the report.)

**6c. Merge (default).** Merge PRs in the wave **one at a time** (not concurrently), using
the repo's merge-commit convention (check `gh repo view --json
mergeCommitAllowed,squashMergeAllowed,rebaseMergeAllowed`; match what the repo's history
uses — prefer `--merge` if merge commits are allowed and used, else `--squash`):
```
gh pr merge <n> --merge        # or --squash, per repo convention
```
After each merge, `git pull --ff-only origin main` in the target repo. Mark that ticket
**satisfied**.

**6d. Conflict handling within a wave.** After merging the first PR of a wave, a later
same-wave PR may go `CONFLICTING` / `DIRTY` (the two branched from the same base and
touched overlapping files). Detect with `gh pr view <n> --json mergeable,mergeStateStatus`
(or `git merge-tree`). When it conflicts, **resume that ticket's agent** and instruct it
to: `git fetch origin && git merge origin/main` in its worktree, resolve conflicts
**keeping both sides' intent** (the just-merged sibling's changes AND its own), re-run
lint/build/tests, push, re-green CI, and report MERGEABLE/CLEAN. Then merge it. (If the
agent is unavailable, spawn a software-engineer with the same instructions.)

**6e. Optional cleanup.** After a ticket merges, you may remove its worktree
(`git worktree remove --force <dir>`) to keep the workspace tidy. Skip if you want to
preserve it for inspection.

**Only advance to the next wave once every ticket in the current wave is merged**
(or explicitly surfaced as unmergeable and skipped). Then return to Step 5a.

### Step 7: Final report

When all waves are done, report:

```
=================================================
  ROBOT-SURF-FAN COMPLETE
=================================================
Selector: <selector>
Merged (in order):  TEAM-50 (#22) → TEAM-51 (#24) → TEAM-49 (#23) → TEAM-52 (#25)
Skipped (already done): TEAM-48
Not merged / needs attention: <none | list with reason>
main is now at: <short sha>

Notable per-ticket notes / non-blocking nits:
  - <ticket>: <nit>
=================================================
```

Then offer (do not auto-do): moving the merged tickets to Done in Linear, and cleaning up
any remaining worktrees.

## Design notes & guardrails

- **Auto-merge is the default and is outward/irreversible.** It is gated on green CI +
  code-review approval + clean mergeability. If the invoking user has not clearly
  authorized auto-merging in this session, confirm once before the first merge, or run
  `--no-merge`. Never merge a PR whose CI is red or whose review requested changes.
- **A ticket becomes a satisfied blocker only when MERGED**, not when its PR opens — this
  is what makes waves correct. Computing the next wave after the current one fully merges
  guarantees each ticket branches from a `main` that contains its dependencies.
- **Merge the larger PR first** within a wave when you can tell (more changed files) — it
  minimizes rebase pain, since smaller siblings rebase onto it rather than the reverse.
- **Concurrency:** keep `MAX_PARALLEL` modest (default 3). Each per-ticket agent itself
  spawns sub-agents (planner/engineer/reviewer), so the true agent count is a multiple.
- **Idempotent-ish:** re-running after a partial run is safe — Step 3 skips already-merged
  tickets and recomputes waves from the current `main`.
- **The dashboard comes for free:** because each per-ticket agent writes
  `.claude-surf-status.json` in its worktree, the Claude Surf desktop app lists every
  fanned-out worktree and its live status with no extra wiring.

## Error handling summary

| Situation | Action |
|---|---|
| No selector | Print usage, stop |
| Parent has no children | Treat as single-ticket fan-out (one `/robot-surf`) |
| Ticket already Done/merged | Skip, count as satisfied blocker |
| Open external blocker | List under "Blocked (won't run)", exclude from waves |
| Dependency cycle | Report offending tickets + unmet blockers, stop |
| Linear status update to In Progress fails | Warn and continue the wave; never block on it |
| Per-ticket agent stuck on CI | Check PR; resume agent to review once green |
| CI red after fixes | Don't merge; surface the failing checks; continue other tickets |
| Code review REQUEST_CHANGES (blocker) | Up to 2 fix rounds; else surface, don't merge |
| Same-wave PR conflict after a merge | Resume agent to merge main + resolve; re-green; then merge |
| `--no-merge` | Open PRs only; downstream waves that depend on them won't start |

## Notes

- Runs in the **current** terminal/agent (like `/robot-surf`), not a new one.
- A full multi-wave run can take a long time and consumes meaningful API quota
  (per-ticket agents × their sub-agents).
- All git operations happen on feature branches in per-ticket worktrees; `main` only ever
  advances via merges + `git pull --ff-only`.
- This skill is the natural successor to `/linear-surf`: plan the epic into per-area
  tickets with `/linear-surf`, then `/robot-surf-fan <epic-id>` to build them all.
