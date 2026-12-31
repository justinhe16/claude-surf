# Robot Surf Core - the shared autonomous workflow

This file is the single source of the robot-surf workflow. It is a reference file, not a
skill: nothing invokes it directly. Two skills read it and follow it step by step:

- `/robot-surf` resolves a Linear ticket into the inputs below, then runs this core.
- `/robot-surf-prompt` turns a freeform prompt into the same inputs, then runs this core.

Everything that differs between the two skills is an input value set by the wrapper.
Change workflow behaviour here, once. Change how the work is described (ticket vs prompt)
in the wrapper.

## Inputs

The wrapper sets every one of these before the first core step. Placeholders written
`<LIKE_THIS>` in the steps below stand for these values. If one is missing, stop and say
which.

| Input | Meaning |
|-------|---------|
| `SOURCE` | Name of the invoking skill (`robot-surf` or `robot-surf-prompt`). Written as `origin` in the metadata file. |
| `TASK_ID` | Identifier of the work: a ticket ID such as `ENG-123`, or a generated `TASK-<YYYYMMDD>-<HHMMSS>`. |
| `TASK_TITLE` | Short title. Used in the PR title. |
| `BRANCH_NAME` | Branch to create or reuse. |
| `KIND` | `Ticket` or `Task`: the noun used in reports (`<kind>` is the same word in lower case). |
| `ID_KEY` | JSON key that carries `TASK_ID` in the status and metadata files (`ticketId` or `taskId`). |
| `META_EXTRA` | One extra metadata line, for example `"ticketTitle": "<title>"` or `"taskPrompt": "<original prompt>"`. |
| `WORK_LABEL` | How agents are told what they are working on, for example `Linear ticket ENG-123` or `task TASK-20260112-143022`. |
| `CONTEXT_BLOCK` | The full spec, as the block pasted into every agent prompt (ticket title and description, or the full original prompt). |
| `PR_BODY_RULE` | What the PR description must include (the Linear ticket link, or the task prompt). |
| `REPORT_HEADER` | The line or lines that identify the work in the "ready for review" announcement. |
| `RERUN_HINT` | How to resume after monitoring stops (the command to re-run). |
| `ROBOT_SURF_DIR` | Directory that holds this file and `scripts/`. The wrapper resolves it. |

## Step list

The workflow is these steps, in this order:

1. `worktree` - Create Git Worktree
2. `enter` - Change to Worktree Directory
3. `status-start` - Write Live Status File
4. `assess` - Assess Task Complexity
5. `plan` - Create Implementation Plan (If Complex)
6. `implement` - Spawn Software Engineer Agent
7. `ci` - Verify PR and CI Status
8. `verify` - Verify Acceptance Criteria
9. `review` - Spawn Code Reviewer Agent
10. `iterate` - Iteration Loop
11. `announce` - Announce PR Ready and Start Human Review Monitoring
12. `human-review` - Poll for Human Reviews
13. `cleanup` - Close Out After Merge (tracker, worktree, branches)

Steps refer to each other by name, never by number. To add a step, add a line to this list
at the right position and a `### Core step` section with the same name in the same
position below; nothing else needs renumbering. (`verify` was added this way: it is a
check that must pass before code review, so it sits between `ci` and `review`.)

## Conventions

### Shell variables

The snippets below share variables (`WORKTREE_DIR`, `MAIN_BRANCH`, `PR_NUMBER`,
`ROBOT_SURF_DIR` and so on). Shell state does not carry over from one command run to
the next, so remember each resolved value and write it out in later commands.

### Status updates

The live status file (`.claude-surf-status.json` in the worktree) is written by one helper
script. Wherever a step says **Update status:** followed by a message, run:

```bash
bash "$ROBOT_SURF_DIR/scripts/write-status.sh" \
  --dir "$WORKTREE_DIR" \
  --id-key "<ID_KEY>" --id "<TASK_ID>" \
  --message "<the message>"
```

Do not write the status JSON by hand. The helper is the only place that knows its shape.

## Steps

### Core step `worktree`: Create Git Worktree

Execute the same logic as /solo-surf:

```bash
# Must be inside a git repository
if ! git rev-parse --show-toplevel >/dev/null 2>&1; then
    echo "Error: Not in a git repository."
    exit 1
fi

# Detect the default branch (never assume its name)
MAIN_BRANCH="$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||')"
if [ -z "$MAIN_BRANCH" ]; then
    MAIN_BRANCH="$(gh repo view --json defaultBranchRef -q '.defaultBranchRef.name' 2>/dev/null)"
fi
if [ -z "$MAIN_BRANCH" ]; then
    echo "Error: Could not detect the default branch. Try: git remote set-head origin --auto"
    exit 1
fi

# Configuration
MAIN_REPO_DIR="$(git rev-parse --show-toplevel)"
REPO_NAME=$(basename "$MAIN_REPO_DIR")
WORKTREE_BASE_DIR="$HOME/Projects"
# Sanitize branch name for directory (replace slashes with dashes)
SAFE_BRANCH_NAME="$(printf '%s' "$BRANCH_NAME" | tr '/' '-')"
WORKTREE_DIR="$WORKTREE_BASE_DIR/$REPO_NAME-$SAFE_BRANCH_NAME"

# Check if worktree already exists
if [ -d "$WORKTREE_DIR" ]; then
    echo "Worktree already exists at: $WORKTREE_DIR"
    echo "Using existing worktree..."
else
    # Fetch and create worktree
    git fetch origin

    if git ls-remote --exit-code --heads origin "$BRANCH_NAME" >/dev/null 2>&1; then
        git worktree add "$WORKTREE_DIR" "$BRANCH_NAME"
    else
        # New branch from the freshly fetched default branch. Naming the remote ref
        # (and --no-track) matters: a bare branch name that does not exist locally makes
        # git check out the default branch itself instead of creating the new branch.
        git worktree add --no-track -b "$BRANCH_NAME" "$WORKTREE_DIR" "origin/$MAIN_BRANCH"
    fi
fi

# Copy config files
# (same as /solo-surf: .env*, .envrc, .python-version, .node-version, .claude/*, .mcp.json)

# Write metadata file
cat > "$WORKTREE_DIR/.claude-surf-meta.json" <<EOF
{
  "origin": "<SOURCE>",
  "createdAt": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")",
  "<ID_KEY>": "<TASK_ID>",
  <META_EXTRA>,
  "branchName": "$BRANCH_NAME",
  "repoName": "$REPO_NAME",
  "mainRepo": "$MAIN_REPO_DIR"
}
EOF
```

Fill the placeholders in as literal text and keep the file valid JSON: escape double
quotes and newlines in the values. The heredoc is unquoted, so the shell still reads
backslashes, `$` and backticks: put a backslash before any `$` or backtick character in a
title or prompt so the shell does not expand it, and write each literal backslash as four
(the shell halves them, and JSON halves them again). After writing, check that the file
parses as JSON.

Report:
```
Created worktree at: $WORKTREE_DIR
Branch: $BRANCH_NAME
<KIND>: <TASK_ID>
Metadata written: .claude-surf-meta.json
```

### Core step `enter`: Change to Worktree Directory

```bash
cd "$WORKTREE_DIR"
```

All subsequent operations happen in the worktree.

### Core step `status-start`: Write Live Status File

Write `.claude-surf-status.json` to indicate Claude is active.

**Update status:** `Starting...`

### Core step `assess`: Assess Task Complexity

**Update status:** `Planning...`

Spawn the staff-engineer-planner agent to assess if the task needs detailed planning:

```
Spawn staff-engineer-planner agent with:

Task: Assess complexity for <WORK_LABEL>

<CONTEXT_BLOCK>

Your job:
1. Read CLAUDE.md, ARCHITECTURE.md (if present), and at least one analogous existing feature/module so your assessment reflects THIS repo's conventions, not generic best practices.
2. Explore the codebase to understand what this task requires
3. Determine if this is SIMPLE (can implement directly) or COMPLEX (needs planning)
4. Return your assessment with reasoning, including which existing patterns/files the implementation should mirror

Please provide your assessment in the standard format (ASSESSMENT: SIMPLE or COMPLEX).
```

Wait for the agent to complete and return one of:
- **ASSESSMENT: SIMPLE** - Skip detailed planning, go directly to implementation
- **ASSESSMENT: COMPLEX** - Proceed to detailed planning phase

Store the assessment result for use in next steps.

### Core step `plan`: Create Implementation Plan (If Complex)

**This step only runs if staff-engineer-planner returned ASSESSMENT: COMPLEX**

If the task is COMPLEX, use Claude Code's built-in Plan agent to create a detailed implementation plan:

```
Spawn Plan agent with:

Task: Create implementation plan for <WORK_LABEL>

<CONTEXT_BLOCK>

Staff Engineer Assessment:
<paste the full assessment from staff-engineer-planner>

Your job:
1. Read CLAUDE.md, ARCHITECTURE.md (if present), and at least one analogous existing feature so the plan is grounded in THIS repo's conventions
2. Create a detailed, step-by-step implementation plan
3. Identify all files that need to be created or modified — for each NEW file, name the existing analogous file in the codebase it should mirror (e.g. "follows the pattern of app/features/X/...")
4. Consider architectural trade-offs and explain decisions; explicitly call out and justify any deviation from established patterns
5. Highlight potential risks and mitigation strategies
6. Provide a clear execution order for the changes

The plan should be actionable for the software-engineer agent.
```

Wait for the Plan agent to complete and return:
- Detailed implementation plan
- List of files to modify
- Architectural decisions
- Risk assessment

Store the plan for passing to software-engineer in the next step.

**If the task is SIMPLE, skip this step entirely** and proceed directly to `implement`.

### Core step `implement`: Spawn Software Engineer Agent

**Update status (before spawning):** `Implementing...`

Use the Task tool to spawn the software-engineer agent with full context.

**If a plan was created (COMPLEX task):**

```
Spawn software-engineer agent with:

Task: Implement <WORK_LABEL>

<CONTEXT_BLOCK>

Implementation Plan:
<paste the full plan from the Plan agent>

Requirements:
1. Follow the implementation plan provided
2. Match existing codebase patterns — read CLAUDE.md and the analogous files identified in the plan; mirror their structure, naming, and conventions. Do not introduce new patterns when an established one exists.
3. Implement the feature as described
4. Before committing, run the project's own quality checks (lint, format, type checks, security/architecture linters, circular-import checks if any) AND the test suite. Only commit when they're all clean.
5. Run tests until they pass
6. Create a PR with title: "<TASK_ID>: <TASK_TITLE>"
7. <PR_BODY_RULE>
8. Monitor CI/CD - if checks fail, fix and push
9. Report back when PR is green and ready for review

Branch: <BRANCH_NAME>
Worktree: <worktree-dir>
```

**If no plan (SIMPLE task):**

```
Spawn software-engineer agent with:

Task: Implement <WORK_LABEL>

<CONTEXT_BLOCK>

Requirements:
1. Read CLAUDE.md and at least one analogous existing feature/module before writing code; match the repo's established patterns, naming, and conventions
2. Implement the feature as described
3. Before committing, run the project's own quality checks (lint, format, type checks, security/architecture linters, circular-import checks if any) AND the test suite. Only commit when they're all clean.
4. Run tests until they pass
5. Create a PR with title: "<TASK_ID>: <TASK_TITLE>"
6. <PR_BODY_RULE>
7. Monitor CI/CD - if checks fail, fix and push
8. Report back when PR is green and ready for review

Branch: <BRANCH_NAME>
Worktree: <worktree-dir>
```

Wait for the agent to complete and return:
- PR URL
- PR number
- Summary of implementation
- CI status

**If software-engineer fails or gets stuck:**
Report the error and stop execution. Don't proceed to code review if implementation failed.

### Core step `ci`: Verify PR and CI Status

**Update status:** `Waiting for CI...`

After software-engineer completes:

```bash
# Get PR number
PR_NUMBER=$(gh pr view --json number -q '.number')

# Check CI status
gh pr checks $PR_NUMBER
```

**If CI is still running:**
Poll until complete (with timeout of 15 minutes):
```bash
gh pr checks $PR_NUMBER --watch
```

Run the watch in the foreground. When it returns, confirm the result with a plain
`gh pr checks $PR_NUMBER` before moving on: a watch can return before every check has
registered, or be cut short by a command timeout.

**If CI fails after software-engineer's attempts:**
Report failure and stop:
```
Error: CI checks are failing and software-engineer could not resolve them.

PR: <pr-url>
Failed checks: <list of failed checks>

Please review the failures manually and re-run /<SOURCE> or fix manually.
```

### Core step `verify`: Verify Acceptance Criteria

**Update status:** `Verifying...`

CI shows that the code builds and its tests pass. This step checks what was actually asked
for: every acceptance criterion, one by one, with evidence. It runs once CI is green and
before code review.

**1. List the acceptance criteria.**

Take them from `<CONTEXT_BLOCK>` (the ticket description, or the prompt): an "Acceptance
criteria" section, a definition of done, or a checklist of requirements. One criterion per
item, in the author's wording and order.

If the spec states none, write down the criteria you infer from it and mark each one
`(inferred)`.

Keep the list. Every verify run in this workflow checks the same list: criteria are not
added, dropped or reworded between runs.

**2. Check every criterion.**

Look for a verify skill in the target repo:

```bash
if [ -f "$WORKTREE_DIR/.claude/skills/verify/SKILL.md" ]; then
    echo "verify skill: found"
else
    echo "verify skill: none"
fi
```

**If the repo has a verify skill, run it** with the PR number (or the branch) and the
criteria list. Spawn a fresh agent for it, so the check does not lean on the context of
the agent that wrote the code. If you cannot spawn agents, read the skill file and follow
it yourself.

```
Spawn general-purpose agent with:

Task: Verify PR #<pr-number> for <WORK_LABEL>

Read .claude/skills/verify/SKILL.md in the worktree and follow it.

PR: <pr-url>
Branch: <BRANCH_NAME>
Worktree: <worktree-dir>

Acceptance criteria:
<the criteria list, one per line, inferred ones marked (inferred)>

Rules:
1. Check every criterion in the list. Do not add, drop or reword criteria.
2. Never merge, deploy, or edit product code. You verify; you do not fix.
3. Return a markdown table with one row per criterion and three columns: Criterion | Result | Evidence. Result is exactly one of: pass, fail, not verifiable.
4. After the table, return exactly one line: VERIFY: PASS, VERIFY: FAIL or VERIFY: PARTIAL
```

That is the whole contract a repo's `.claude/skills/verify/SKILL.md` has to honour:

- **Input:** a branch or PR number, and the list of criteria.
- **Output:** a markdown table, one row per criterion (criterion | pass / fail / not
  verifiable | evidence), then one line: `VERIFY: PASS`, `VERIFY: FAIL` or
  `VERIFY: PARTIAL`.
- **Limits:** it never merges, deploys or edits product code.

How the skill checks a criterion (start the app, drive a browser, call an API, run a
script) is up to the repo.

If what comes back breaks the contract (no table, a criterion with no row, no `VERIFY:`
line), do not guess a result. Check the criteria yourself as described next, and say in
the comment that the verify skill's output could not be used.

**If the repo has no verify skill, the run continues.** Check each criterion yourself by
the best means available: the test suite, a test that covers the criterion, running the
code, reading the diff. Fill in the same table. Say plainly `no verify skill in this repo`
in the PR comment and in the final report.

**How to fill in a row**, with or without a skill:

- `pass`: the criterion was checked and is met. The evidence says how it was checked.
- `fail`: the criterion was checked and is not met. The evidence says what happened
  instead.
- `not verifiable`: nothing at hand can show it either way (no credentials, no way to
  start the app, a judgement only a human can make). The evidence says why. A check that
  could not be run is `not verifiable`: never `fail`, and never `pass` on the strength of
  the implementer's own summary.

**The result line** follows from the rows:

| Rows | Result line |
|------|-------------|
| Every row is `pass` | `VERIFY: PASS` |
| At least one row is `fail` | `VERIFY: FAIL` |
| No row is `fail`, at least one is `not verifiable` | `VERIFY: PARTIAL` |

If a skill's result line disagrees with its own rows, go by the rows.

**3. Post the table as a PR comment headed Verification.**

The comment has exactly this shape:

```
## Verification

Checked by: <the repo's verify skill | no verify skill in this repo>
Commit: <short SHA of the PR head that was checked>

| Criterion | Result | Evidence |
|-----------|--------|----------|
| <criterion 1> | pass | <what was run or read, and what it showed> |
| <criterion 2> (inferred) | not verifiable | <why it could not be checked> |
| <criterion 3> | fail | <what happened instead> |

VERIFY: FAIL
```

- The first line is exactly `## Verification` and the last line is exactly the result
  line. `/robot-surf-fan`'s merge gate reads both.
- One row per criterion, in the order of the list. An inferred criterion keeps its
  `(inferred)` mark.
- Evidence is concrete: a command and its outcome, a test name, a file and line, a URL.
  "Looks right" is not evidence.
- Write a `|` inside a cell as `\|`, and keep each row on one line.
- Anything else worth saying goes on its own line after `Commit:`, never after the result
  line. Two things must be said there when they apply: the verify skill's output could
  not be used, or the branch itself changes something under `.claude/skills/verify/`
  (the reviewer should know that the check was changed by the change it checks).
- Every verify run posts a new comment. Do not edit an earlier one: the newest comment is
  the current result.

Write the comment to a temporary file outside the worktree (so it is never committed) and
post it from the file. A table passed on the command line is easily mangled by shell
quoting:

```bash
gh pr comment $PR_NUMBER --body-file "<path to the comment file>"
```

Keep the table and its result line: `review` hands them to the code reviewer, and the
reports at the end of the run state the result.

**4. Act on the result.**

- `VERIFY: PASS`: go on to `review`.
- `VERIFY: PARTIAL`: go on to `review`. The criteria marked `not verifiable` are named in
  the final report, for a human to check.
- `VERIFY: FAIL`: do not go on to `review`. Run a fix round.

**A fix round** goes back to implementation, then re-runs CI and verify.

**Update status:** `Fixing failed verification (round <n>)`

Spawn software-engineer with the failing rows:

```
Spawn software-engineer agent with:

Task: Fix failed verification for PR #<pr-number> (Round <n>)

<CONTEXT_BLOCK>

Verification result:
<paste the full verification table and its VERIFY line>

Instructions:
1. Fix the code so that every criterion marked fail is met
2. Do not edit the verify skill, and do not weaken or delete tests, to get a pass
3. Run the project's quality checks and the test suite
4. Push fixes to the PR
5. Wait for CI to pass
6. Report back when ready for re-verification
```

Then run `ci` again, and then this step again from part 2, with the same criteria list.

**At most two fix rounds per run.** Count them across the whole run, including a
`VERIFY: FAIL` that comes up after a code-review fix in `iterate`. If verify still returns
`VERIFY: FAIL` after the second fix round, stop. Do not run `review`, and do not ask
anyone for review.

**Update status:** `Verification failed`

```
Error: Verification is still failing after 2 fix rounds.

PR: <pr-url>
<KIND>: <TASK_ID>
Verification: VERIFY: FAIL (<the repo's verify skill | no verify skill in this repo>)

Failing criteria:
<the rows marked fail in the newest verification table, with their evidence>

The PR was not announced as ready for review. Please look at the failing criteria,
then fix them manually or re-run /<SOURCE>.
```

### Core step `review`: Spawn Code Reviewer Agent

**Update status:** `Code review...`

Once `verify` has returned `VERIFY: PASS` or `VERIFY: PARTIAL`, spawn the code-reviewer
agent. It gets the verification table along with the PR:

```
Spawn code-reviewer agent with:

Task: Review PR #<pr-number> for <WORK_LABEL>

PR URL: <pr-url>

<CONTEXT_BLOCK>

Verification (the result of the verify step, also posted on the PR as a comment headed "Verification"):
<paste the verification table and its VERIFY line>

Instructions:
1. Review the PR for quality, security, and correctness
2. Check that it properly addresses the <kind> requirements. The verification table is evidence to weigh against the diff, not a verdict: look hardest at criteria marked not verifiable or (inferred)
3. Post your review using gh pr review
4. If you find issues, use REQUEST_CHANGES
5. If it looks good, APPROVE the PR
6. If GitHub rejects the review because the reviewer is the PR author (it blocks approving or requesting changes on your own PR), post the verdict with gh pr comment instead, in a comment whose first line is exactly "Code review verdict: APPROVE" or "Code review verdict: REQUEST_CHANGES"
7. Report back with your verdict and any comments
```

Wait for the agent to complete and return:
- Verdict: APPROVED or REQUEST_CHANGES
- Summary of feedback
- List of issues (if any)

### Core step `iterate`: Iteration Loop

**If code-reviewer returns REQUEST_CHANGES:**

**Update status:** `Addressing feedback...`

Spawn software-engineer again with the feedback:

```
Spawn software-engineer agent with:

Task: Address code review feedback for PR #<pr-number>

Feedback from code-reviewer:
<paste the full review feedback>

Instructions:
1. Address each piece of feedback
2. Push fixes to the PR
3. Wait for CI to pass
4. Report back when ready for re-review
```

Then run `ci` and `verify` again on the new head, and spawn code-reviewer again to
re-review (as in `review`) with the fresh verification table: the table must describe the
code under review. A `VERIFY: FAIL` here is handled as in `verify`, and its fix rounds
count toward the same cap of two.

**Maximum iterations: 3**

If after 3 iterations code-reviewer still requests changes:
```
Warning: Maximum review iterations (3) reached.

PR: <pr-url>
<KIND>: <TASK_ID>
Status: Code reviewer still has concerns after 3 rounds.
Verification: <result line of the newest verify run>

Outstanding issues:
<list remaining issues>

Please review manually and address remaining concerns.
```

### Core step `announce`: Announce PR Ready and Start Human Review Monitoring

**Update status:** `Awaiting human review`

When code-reviewer returns APPROVED:

```
=================================================
  PR READY FOR HUMAN REVIEW
=================================================

<REPORT_HEADER>
PR: <pr-url>
Branch: <BRANCH_NAME>

Summary:
<brief summary of what was implemented>

Review Notes:
<any notes from code-reviewer>

CI Status: All checks passing
Verification: <VERIFY: PASS | VERIFY: PARTIAL> (<the repo's verify skill | no verify skill in this repo>)
Not verified: <the criteria marked not verifiable, or "none">

Now monitoring for human review feedback...
Will automatically address any review comments.

=================================================
```

### Core step `human-review`: Poll for Human Reviews

After announcing the PR is ready, continuously poll for human review feedback.

**Polling logic:**
```bash
PR_NUMBER=$(gh pr view --json number -q '.number')
ITERATION_COUNT=0
MAX_ITERATIONS=10
START_TIME=$(date +%s)
MAX_DURATION=7200  # 2 hours in seconds

while true; do
  # Check elapsed time
  CURRENT_TIME=$(date +%s)
  ELAPSED=$((CURRENT_TIME - START_TIME))

  if [ $ELAPSED -gt $MAX_DURATION ]; then
    echo "Timeout: Stopped monitoring after 2 hours"
    break
  fi

  # Check PR state
  PR_STATE=$(gh pr view $PR_NUMBER --json state -q '.state')

  if [ "$PR_STATE" = "MERGED" ]; then
    echo "PR has been merged! 🎉"
    break
  elif [ "$PR_STATE" = "CLOSED" ]; then
    echo "PR has been closed."
    break
  fi

  # Check for human reviews
  REVIEWS=$(gh pr view $PR_NUMBER --json reviews -q '.reviews[] | select(.author.login != "github-actions[bot]") | {author: .author.login, state: .state, body: .body}')

  # Check if there are any REQUEST_CHANGES reviews
  NEEDS_CHANGES=$(echo "$REVIEWS" | grep -c "REQUEST_CHANGES" || true)

  if [ "$NEEDS_CHANGES" -gt 0 ]; then
    # Extract review comments
    REVIEW_COMMENTS=$(gh pr view $PR_NUMBER --json reviews -q '.reviews[] | select(.state == "CHANGES_REQUESTED") | "**@\(.author.login):**\n\(.body)\n"')

    # Also get inline comments from reviews
    INLINE_COMMENTS=$(gh pr view $PR_NUMBER --json reviews -q '.reviews[].comments[]? | "**\(.path):\(.line)**\n\(.body)\n"')

    # Also get general PR comments
    PR_COMMENTS=$(gh pr view $PR_NUMBER --json comments -q '.comments[] | select(.author.login != "github-actions[bot]") | "**@\(.author.login):**\n\(.body)\n"')

    ITERATION_COUNT=$((ITERATION_COUNT + 1))

    if [ $ITERATION_COUNT -gt $MAX_ITERATIONS ]; then
      echo "Maximum iterations ($MAX_ITERATIONS) reached. Stopping automated fixes."
      break
    fi

    # Break out of bash and spawn software-engineer
    break
  fi

  # Sleep before next poll
  sleep 60
done
```

**When human requests changes:**

**Update status:** `Addressing human feedback (round $ITERATION_COUNT)`

Spawn software-engineer to address the feedback:

```
Spawn software-engineer agent with:

Task: Address human review feedback for PR #<pr-number> (Round <iteration-count>)

Human Review Feedback:
<paste review comments, inline comments, and PR comments>

Instructions:
1. Carefully read all review comments
2. Address each piece of feedback
3. Push fixes to the PR
4. Wait for CI to pass
5. Report back when ready

Do NOT approve or merge the PR yourself - wait for human approval.
```

After software-engineer completes, return to polling (go back to the start of `human-review`).

**When PR is merged or closed:**
```
=================================================
  PR COMPLETED
=================================================

<KIND>: <TASK_ID>
PR: <pr-url>
Status: <MERGED or CLOSED>
Verification: <result line of the newest verify run>, checked at commit <short SHA>

Total human feedback rounds: <iteration-count>

Cleanup (step `cleanup`):
  Tracker:   <Done | left open as <state>: <what is left> | n/a (task)>
  Parent:    <closed <PARENT-ID> | left open: <n> children still open | none>
  Worktree:  <removed | kept: <reason>>
  Branches:  <local + remote deleted | <what was kept and why>>

=================================================
```

**When timeout or max iterations reached:**
```
=================================================
  MONITORING STOPPED
=================================================

<KIND>: <TASK_ID>
PR: <pr-url>
Status: Still open, awaiting review
Verification: <result line of the newest verify run>, checked at commit <short SHA>

Reason: <Timeout after 2 hours / Maximum iterations reached>

The PR is still open. You can:
1. Continue reviewing and providing feedback manually
2. <RERUN_HINT>
3. Merge the PR if satisfied

Worktree location: <worktree-dir>
To clean up: git worktree remove <worktree-dir>

=================================================
```

Then run step `cleanup` (only when the PR was MERGED). When the PR was CLOSED without
merging, or monitoring stopped, skip `cleanup`: keep the worktree and both branches, and
say so in the report.

### Core step `cleanup`: Close Out After Merge

**Runs automatically** as soon as the PR is merged, with no prompt to the person. Its job
is the bookkeeping people otherwise ask for by hand every time: the tracker reflects what
is really left, and nothing the run created is left behind. It touches only what this run
created: its own worktree, its own branch, its own ticket (and that ticket's parent).

**Update status:** `Cleaning up after merge`

**1. Confirm the merge.**
```bash
gh pr view <pr-number> --json state,mergeCommit,headRefName,headRefOid
git -C <main-repo> fetch origin
git -C <main-repo> merge-base --is-ancestor <mergeCommit.oid> origin/<default-branch>
```
Proceed only when `state` is `MERGED` and the merge commit is on the default branch.
Otherwise stop `cleanup`, keep everything, and report why.

**2. Update the tracker** (only when `KIND` is `Ticket`; for a `Task` write `n/a (task)`).
The GitHub integration often moves the ticket to Done on merge by itself, so the ticket
may already say Done. Do not take that as the answer: decide from the ticket's content.

a. Re-read the ticket description (and its comments). Sort every acceptance item and
   checklist line into one of:
   - **proved**: the `verify` step or CI demonstrated it on this PR;
   - **post-merge**: needs something after the merge, for example a deploy to staging or
     production, a script or backfill run against a real environment, a check on a
     device or a third-party dashboard, a human sign-off, or a real-money test;
   - **not done**: in scope for this PR but not achieved (should be rare after `verify`).
b. Tick the **proved** checkboxes in the description (edit only those lines; never tick
   one you did not prove).
c. Set the status:
   - No post-merge and no not-done items: status **Done**.
   - Any post-merge or not-done items: status back to the team's unstarted state (for
     example **Todo**), never Done. If the team has a `prod-deploy` label and an item
     waits on a production deploy, add that label.
d. Post **one** comment: the PR link and merge commit, the verification result line, and
   either "Done, nothing left" or a short checklist of exactly what is left and who does
   it (agent or human), with the commands where they are known. Note any follow-up
   tickets filed for review nits.
e. **Parent:** if the ticket has a parent and every child of that parent is now completed
   or canceled, and the parent's own description has no unticked items, move the parent
   to Done with a one-line comment naming the children. Otherwise leave it, and say how
   many children are still open.

**3. Remove the worktree and branches.**
```bash
# Stop any background process this run started in the worktree (dev server, watcher)
# by the pid you recorded when you started it. Never kill processes you did not start.
cd <main-repo>
if [ -z "$(git -C <worktree-dir> status --porcelain)" ]; then
  git worktree remove <worktree-dir>          # no --force: refuses if anything is unsaved
else
  echo "kept: uncommitted changes"           # keep it and report it; never discard work
fi
# The local branch: -d first; a squash or rebase merge makes -d refuse, so use -D only when
# the branch tip is exactly the PR head that was merged.
git branch -d <branch> 2>/dev/null || {
  [ "$(git rev-parse <branch>)" = "<headRefOid>" ] && git branch -D <branch>
}
# The remote branch, unless the repo already deleted it on merge.
git ls-remote --exit-code --heads origin <branch> >/dev/null && git push origin --delete <branch>
git worktree prune
```
If the worktree was kept, keep the local branch too.

**4. Report** the result in the `Cleanup` block of the PR COMPLETED report above.

## Error Handling Summary (core)

| Error | Message |
|-------|---------|
| Not in a git repo | "Error: Not in a git repository..." |
| Default branch not detectable | "Error: Could not detect the default branch..." |
| Worktree creation fails | "Error: Could not create worktree..." |
| Software-engineer fails | "Error: Implementation failed..." |
| CI persistently fails | "Error: CI checks are failing..." |
| Verification still fails after two fix rounds | "Error: Verification is still failing..." |
| Max iterations reached | "Warning: Maximum review iterations reached..." |

Input errors (missing ticket ID, vague prompt, ticket not fetchable) belong to the wrappers.

## Notes (core)

- The workflow runs in the CURRENT terminal, not a new one (unlike /solo-surf)
- The entire workflow can take 10-30+ minutes depending on complexity
- After PR creation, the agent will poll for human reviews for up to 2 hours or 10 feedback rounds
- Each agent iteration consumes API quota
- Planning step adds 2-5 minutes but can save significant rework time for complex tasks
- Simple tasks skip detailed planning and go straight to implementation
- After CI is green and before code review, every acceptance criterion is checked and the table is posted on the PR as a comment headed Verification. The target repo's `.claude/skills/verify/SKILL.md` does the checking when there is one; without one the run still continues and says `no verify skill in this repo`
- A failed verification gets at most two fix rounds; after that the run stops without requesting review
- Fixes made for human review feedback are not verified again, so the closing reports name the commit that the newest verification checked
- The workflow creates the worktree but operates within it (slashes in branch names are converted to dashes)
- New branches start from the freshly fetched remote default branch, detected from `origin/HEAD` (falling back to `gh repo view`); no branch name is hard-coded
- All git operations happen on the feature branch, never on the default branch
- Polling checks every 60 seconds for new human review comments
- Agent automatically addresses REQUEST_CHANGES reviews by spawning software-engineer
- Monitoring stops when PR is merged, closed, timeout (2h), or max iterations (10) reached
- After a merge, step `cleanup` runs without asking: it sets the ticket to Done only when nothing is left after the merge (otherwise back to Todo with a comment listing what is left), closes the parent once all its children are done, and removes this run's worktree and branches. A dirty worktree is kept and reported, never discarded
