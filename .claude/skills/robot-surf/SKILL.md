---
name: robot-surf
description: Fully autonomous ticket implementation. Takes a Linear ticket, creates a worktree, implements the feature, handles CI/CD, runs code review, and delivers a PR ready for human eyes. Usage: /robot-surf <linear-ticket-id>
allowed-tools: Bash, Read, Edit, Write, Glob, Grep, Task, WebFetch
---

# Robot Surf - Autonomous Ticket Implementation

Takes a Linear ticket and autonomously:
1. Creates a git worktree for the feature
2. Assesses task complexity using staff-engineer-planner agent
3. Creates detailed implementation plan (if complex)
4. Implements the ticket using the software-engineer agent
5. Creates a PR and monitors CI/CD
6. Verifies each acceptance criterion (with the repo's verify skill, if it has one)
7. Runs code-reviewer agent for feedback
8. Iterates until the PR is ready for human review

This skill is the Linear front end. It resolves the ticket (Steps 0-2), then runs the
shared workflow in `CORE.md` (Step 3). `/robot-surf-prompt` runs the same core from a
freeform prompt, so the workflow itself is written once, in `CORE.md`, not here.

## Usage

```
/robot-surf <linear-ticket-id>
```

**Examples:**
```
/robot-surf ENG-123
/robot-surf PROJ-456
```

## Instructions

### Step 0: Validate Input

**If no ticket ID is provided:**
```
Error: Linear ticket ID is required.

Usage: /robot-surf <linear-ticket-id>

Examples:
  /robot-surf ENG-123
  /robot-surf PROJ-456

The ticket ID is the identifier shown in Linear (e.g., ENG-123).
```
Stop execution and return this message.

**If ticket ID format looks invalid** (should be LETTERS-NUMBERS like ABC-123):
```
Error: Invalid ticket format. Expected format: TEAM-123

Usage: /robot-surf <linear-ticket-id>

Examples:
  /robot-surf ENG-123
  /robot-surf PROJ-456
```
Stop execution and return this message.

### Step 1: Fetch Linear Ticket

Try to fetch the ticket details. There are multiple ways to do this:

**Option A: Linear MCP Server (the hosted connector)**
If Linear MCP tools are available in this session, use them to fetch the ticket. The capability
you need is: read one issue by its identifier, with its title, full description and state.
Tool names differ between Linear MCP builds, so go by capability. In the current build that
is `RetrieveEntities` (entity type `Issue`, id `<ticket-id>`, selecting the description);
`SearchEntities` also resolves an exact identifier.

**Option B: Linear CLI (if installed)**
```bash
linear issue view <ticket-id>
```

**If ticket fetch fails:**
```
Error: Could not fetch Linear ticket "<ticket-id>".

Possible reasons:
1. Ticket ID doesn't exist
2. You don't have access to this ticket
3. Linear MCP server not configured, or not signed in
4. Network error

To set up Linear access, run /prep-surf, or add the hosted Linear MCP connector yourself:

  claude mcp add --transport http --scope user linear https://mcp.linear.app/mcp

Then run /mcp in Claude Code, select "linear", and sign in (OAuth in the browser).
There is no API key to create, paste, or store.

Please verify the ticket ID and try again.
```
Stop execution and return this message.

### Step 2: Extract Ticket Details

From the fetched ticket, extract:
- **Title**: The ticket title (used for branch name and PR title)
- **Description**: Full ticket description (used as implementation spec)
- **Ticket ID**: The identifier (e.g., ENG-123)

Create a branch name from the ticket:
```
BRANCH_NAME="<ticket-id>-<slugified-title>"
# Example: ENG-123 "Add user authentication" → "ENG-123-add-user-authentication"
```

### Step 3: Run the Core Workflow

**3a. Find the core.** The core is `CORE.md`, in the same directory as this `SKILL.md`,
next to `scripts/`. If you know the directory this skill was loaded from, that directory is
`ROBOT_SURF_DIR`. Otherwise resolve it (installed copy first, then a claude-surf checkout):

```bash
ROBOT_SURF_DIR=""
for d in "$HOME/.claude/skills/robot-surf" "$(git rev-parse --show-toplevel 2>/dev/null)/.claude/skills/robot-surf"; do
    if [ -f "$d/CORE.md" ]; then
        ROBOT_SURF_DIR="$d"
        break
    fi
done
echo "ROBOT_SURF_DIR=$ROBOT_SURF_DIR"
```

**If no `CORE.md` is found:**
```
Error: Could not find the robot-surf core (CORE.md).

It ships in the robot-surf skill directory. Run /global-surf from a claude-surf
checkout to install it, then try again.
```
Stop execution and return this message.

**3b. Set the core inputs.** These are everything that is specific to a Linear ticket:

| Core input | Value for /robot-surf |
|------------|-----------------------|
| `SOURCE` | `robot-surf` |
| `TASK_ID` | `<ticket-id>` |
| `TASK_TITLE` | The ticket title |
| `BRANCH_NAME` | The branch name from Step 2 |
| `KIND` | `Ticket` |
| `ID_KEY` | `ticketId` |
| `META_EXTRA` | `"ticketTitle": "<ticket-title>"` |
| `WORK_LABEL` | `Linear ticket <ticket-id>` |
| `CONTEXT_BLOCK` | The block below |
| `PR_BODY_RULE` | `Include the Linear ticket link in the PR description` |
| `REPORT_HEADER` | `Ticket: <ticket-id> - <ticket-title>` |
| `RERUN_HINT` | `Re-run /robot-surf <ticket-id> to resume automated fixes` |
| `ROBOT_SURF_DIR` | The directory found in 3a |

`CONTEXT_BLOCK` for a ticket:
```
Ticket Title: <title>

Ticket Description:
<full description from Linear>
```

**3c. Follow the core.** Read `$ROBOT_SURF_DIR/CORE.md` in full, then carry out every step
in its Step list, in order, from `worktree` through `human-review`. The core is the
workflow: do not skip steps and do not work from memory of an older version.

## Error Handling Summary

| Error | Message |
|-------|---------|
| No ticket ID | "Error: Linear ticket ID is required..." |
| Invalid ticket format | "Error: Invalid ticket format..." |
| Ticket not fetchable | "Error: Could not fetch Linear ticket..." |
| Core not found | "Error: Could not find the robot-surf core..." |
| Worktree, implementation, CI and review errors | See the Error Handling Summary in `CORE.md` |

## Notes

- Example: branch `ENG-123-feature/auth` → `~/Projects/myrepo-ENG-123-feature-auth`
- Everything from worktree creation onward (timing, polling limits, review rounds, status
  updates) is defined in `CORE.md`; see its Notes
- The live status file is written by `scripts/write-status.sh`, called from the core
- `/robot-surf-fan` fans this workflow out across a dependency graph of tickets
