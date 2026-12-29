---
name: robot-surf-prompt
description: Fully autonomous task implementation from a prompt. Takes a freeform task description, creates a worktree, plans if needed, implements the feature, handles CI/CD, runs code review, and delivers a PR. Usage: /robot-surf-prompt "your task description"
allowed-tools: Bash, Read, Edit, Write, Glob, Grep, Task, WebFetch
---

# Robot Surf Prompt - Autonomous Task Implementation

Takes a freeform task prompt and autonomously creates a git worktree, assesses complexity
(staff-engineer-planner), plans if complex, implements (software-engineer), creates a PR
and monitors CI/CD, runs code review (code-reviewer), and iterates until the PR is ready
for human review.

This skill is a thin wrapper. It turns the prompt into task metadata (Steps 0-1), then runs
the same shared workflow as `/robot-surf`: `CORE.md` in the robot-surf skill directory
(Step 2). The workflow is written once, there, and is not repeated here.

## Usage

```
/robot-surf-prompt "your task description here"
```

**Examples:**
```
/robot-surf-prompt "Add user authentication with JWT tokens"
/robot-surf-prompt "Refactor the API client to use axios instead of fetch"
/robot-surf-prompt "Fix the bug where modal doesn't close on escape key"
/robot-surf-prompt "Implement dark mode toggle in settings"
```

## Instructions

### Step 0: Validate Input

**If no prompt is provided:**
```
Error: Task prompt is required.

Usage: /robot-surf-prompt "your task description"

Examples:
  /robot-surf-prompt "Add user authentication"
  /robot-surf-prompt "Fix memory leak in event listeners"
  /robot-surf-prompt "Refactor database layer to use Prisma"

Provide a clear, detailed description of what you want to implement.
```
Stop execution and return this message.

**If prompt is too vague (less than 10 characters):**
```
Error: Task prompt is too vague.

Please provide a detailed description of what you want to implement.

Good examples:
  "Add user authentication with JWT tokens and refresh logic"
  "Refactor the API client to use axios and add retry logic"

Bad examples:
  "fix bug"
  "update code"

Your prompt should clearly describe the goal and any important requirements.
```
Stop execution and return this message.

### Step 1: Generate Task Metadata

From the task prompt, generate:
- **Task ID**: Generate a unique ID using timestamp: `TASK-<YYYYMMDD>-<HHMMSS>` (e.g., `TASK-20260112-143022`)
- **Title**: Create a concise title from the prompt (first 50 chars, remove special chars)
- **Description**: Use the full prompt as the task description
- **Branch Name**: Create a branch name: `<task-id>-<slugified-title>`

Example:
```
Prompt: "Add user authentication with JWT tokens"

Generated:
- Task ID: TASK-20260112-143022
- Title: Add user authentication with JWT tokens
- Branch Name: TASK-20260112-143022-add-user-authentication-jwt
```

### Step 2: Run the Core Workflow

**2a. Find the core.** The core is `CORE.md` in the `robot-surf` skill directory, which sits
next to this skill's directory. If you know the directory this skill was loaded from, use
`../robot-surf` relative to it. Otherwise resolve it (installed copy first, then a
claude-surf checkout):

```bash
ROBOT_SURF_DIR=""
for d in "$HOME/.claude/skills/robot-surf" "$(git rev-parse --show-toplevel 2>/dev/null)/.claude/skills/robot-surf"; do
    if [ -f "$d/CORE.md" ]; then ROBOT_SURF_DIR="$d"; break; fi
done
echo "ROBOT_SURF_DIR=$ROBOT_SURF_DIR"
```

**If no `CORE.md` is found**, stop execution and return: `Error: Could not find the
robot-surf core (CORE.md). /robot-surf-prompt needs the robot-surf skill installed next to
it. Run /global-surf from a claude-surf checkout to install both, then try again.`

**2b. Set the core inputs.** These are everything that is specific to a prompt task:

| Core input | Value for /robot-surf-prompt |
|------------|------------------------------|
| `SOURCE` | `robot-surf-prompt` |
| `TASK_ID` | `<task-id>` from Step 1 |
| `TASK_TITLE` | The generated title |
| `TASK_BODY` | The full original prompt |
| `BRANCH_NAME` | The branch name from Step 1 |
| `KIND` | `Task` |
| `ID_KEY` | `taskId` |
| `META_EXTRA` | `"taskPrompt": "<original-prompt>"` |
| `WORK_LABEL` | `task <task-id>` |
| `CONTEXT_BLOCK` | A line `Task Prompt:` followed by the full original prompt |
| `PR_BODY_RULE` | `Include the task prompt in the PR description` |
| `REPORT_HEADER` | `Task: <task-id>`, then `Prompt: <original prompt>` on the next line |
| `RERUN_HINT` | `Re-run /robot-surf-prompt with the same task to resume automated fixes` |
| `ROBOT_SURF_DIR` | The directory found in 2a |

**2c. Follow the core.** Read `$ROBOT_SURF_DIR/CORE.md` in full, then carry out every step
in its Step list, in order, from `worktree` through `human-review`. The core is the
workflow: do not skip steps and do not work from memory of an older version.

## Error Handling Summary

| Error | Message |
|-------|---------|
| No prompt | "Error: Task prompt is required..." |
| Prompt too vague | "Error: Task prompt is too vague..." |
| Core not found | "Error: Could not find the robot-surf core..." |
| Worktree, implementation, CI and review errors | See the Error Handling Summary in `CORE.md` |

## Notes

- Task IDs are timestamp-based to ensure uniqueness
- Example: branch `TASK-20260112-143022-add-user-auth` → `~/Projects/myrepo-TASK-20260112-143022-add-user-auth`
- Unlike /robot-surf, this doesn't require Linear integration
- Everything from worktree creation onward (timing, polling limits, review rounds, status
  updates) is defined in `CORE.md`; see its Notes
- Compared to /robot-surf: the input is a freeform prompt instead of a Linear ticket ID,
  the metadata is generated from the prompt instead of fetched, and the workflow is the
  same `CORE.md`. Use it for ad-hoc tasks and personal projects
