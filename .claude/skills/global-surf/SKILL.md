---
name: global-surf
description: Installs claude-surf agents and skills globally so they're available in all your projects. Run this after cloning the repo.
allowed-tools: Bash, Read, Glob
---

# Install Claude-Surf Globally

Copies the claude-surf agents and skills to your global Claude configuration (`~/.claude/`), making them available across all projects.

It copies skills and agents only. It never writes `~/.claude/settings.json`, so your own
permission rules, auto mode rules, hooks and model choice stay exactly as they are.

## What this skill owns

Only the names below are ever created or updated under `~/.claude/`. Everything else there
is yours and is never touched or removed.

**Agents** (`~/.claude/agents/<name>.md`):
- orchestrator
- staff-engineer-planner
- software-engineer
- code-reviewer

**Skills** (`~/.claude/skills/<name>/`):
- solo-surf
- robot-surf (includes `CORE.md` and `scripts/write-status.sh`)
- robot-surf-fan
- robot-surf-prompt
- check-surf
- prep-surf
- linear-surf

## Instructions

When invoked, execute these steps:

### Step 1: Confirm You Are in a claude-surf Checkout

```bash
SURF_REPO="$(git rev-parse --show-toplevel 2>/dev/null)"
if [ -z "$SURF_REPO" ] || [ ! -f "$SURF_REPO/.claude/skills/global-surf/SKILL.md" ]; then
    echo "Error: Run /global-surf from inside a claude-surf checkout."
    exit 1
fi
```

Steps 3 to 5 use `SURF_REPO`. Shell variables do not carry over from one command run to
the next, so either run Steps 1 to 6 as one script, or write the resolved path out in each
later command.

### Step 2: Create Global Directories

```bash
mkdir -p "$HOME/.claude/agents"
mkdir -p "$HOME/.claude/skills"
```

### Step 3: Copy Agents

Copy the owned agents by name:

```bash
for agent in orchestrator staff-engineer-planner software-engineer code-reviewer; do
    cp "$SURF_REPO/.claude/agents/$agent.md" "$HOME/.claude/agents/$agent.md"
done
```

### Step 4: Copy Skills

Copy each owned skill directory (except global-surf itself, since it's only needed in this repo):

```bash
for skill in solo-surf robot-surf robot-surf-fan robot-surf-prompt check-surf prep-surf linear-surf; do
    SRC="$SURF_REPO/.claude/skills/$skill"
    DEST="$HOME/.claude/skills/$skill"
    mkdir -p "$DEST"
    # Skip when the installed directory already is the checkout (for example a symlink)
    if [ "$(cd "$SRC" && pwd -P)" = "$(cd "$DEST" && pwd -P)" ]; then
        echo "Skipping $skill: already points at this checkout"
        continue
    fi
    cp -R "$SRC/." "$DEST/"
done
```

The copy only adds and refreshes files inside the owned directories.

Then remove the files that an earlier version installed and this version no longer ships.
Only the exact paths below, all inside the owned directories:

```bash
# robot-surf-fan no longer has a high-risk path check
rm -f "$HOME/.claude/skills/robot-surf-fan/scripts/high-risk-paths.sh"
rmdir "$HOME/.claude/skills/robot-surf-fan/scripts" 2>/dev/null || true
```

Nothing else is deleted.

### Step 5: Settings - Print Suggestions, Change Nothing

The repo ships suggested permissions in `.claude/settings.json`. Do NOT copy that file to
`~/.claude/`, and do not edit `~/.claude/settings.json` in this skill. Print the suggested
entries so the user can add the ones they want:

```bash
echo "=== Suggested permissions.allow entries (NOT installed) ==="
if command -v jq >/dev/null 2>&1; then
    jq -r '.permissions.allow[]' "$SURF_REPO/.claude/settings.json"
else
    cat "$SURF_REPO/.claude/settings.json"
fi
```

Tell the user:
- Their `~/.claude/settings.json` was not changed.
- The entries above are suggestions that cut down permission prompts for the surf skills.
  To use them, they add the ones they want to `permissions.allow` in their own settings
  (by hand, or with `/permissions`).
- Only the `permissions.allow` list is a suggestion. The repo file's other keys (such as
  `model`) are defaults for working in this repo and are not meant to be copied.

If the user explicitly asks you to add entries for them, that is a separate, deliberate
edit outside this skill: make a timestamped backup of their settings file first, add only
the entries they named, and leave every other key as it is.

### Step 6: Verify Installation

```bash
echo "=== Installed Agents ==="
for agent in orchestrator staff-engineer-planner software-engineer code-reviewer; do
    ls -la "$HOME/.claude/agents/$agent.md"
done

echo ""
echo "=== Installed Skills ==="
for skill in solo-surf robot-surf robot-surf-fan robot-surf-prompt check-surf prep-surf linear-surf; do
    ls -la "$HOME/.claude/skills/$skill/SKILL.md"
done
ls -la "$HOME/.claude/skills/robot-surf/CORE.md" "$HOME/.claude/skills/robot-surf/scripts/write-status.sh"
```

### Step 7: Report Success

Tell the user what was installed:

**Agents installed to `~/.claude/agents/`:**
- orchestrator
- staff-engineer-planner
- software-engineer
- code-reviewer

**Skills installed to `~/.claude/skills/`:**
- solo-surf
- robot-surf
- robot-surf-fan
- robot-surf-prompt
- check-surf
- prep-surf
- linear-surf

**Settings:**
- `~/.claude/settings.json` was NOT changed. Repeat the suggested permissions from Step 5 so
  the user can add them if they want fewer prompts.

**How to use:**
- Agents: "Use the orchestrator agent to..." or Claude auto-delegates based on task
- Skills:
  - `/check-surf` — check if all prerequisites are installed
  - `/prep-surf` — install missing prerequisites
  - `/solo-surf feature/my-branch` — create worktree + new terminal
  - `/robot-surf ENG-123` — fully autonomous ticket implementation
  - `/robot-surf-fan ENG-100` — wave-based fan-out: implements an epic's tickets in dependency order (the successor to `/linear-surf`)
  - `/robot-surf-prompt "task"` — autonomous implementation from a freeform prompt (no ticket)
  - `/linear-surf "description"` — deep planning: creates comprehensive, scoped Linear tickets via MCP

## Notes

- **Settings are never overwritten.** This skill copies skills and agents only. It does not
  create, replace or edit `~/.claude/settings.json`; it prints the repo's suggested
  permissions and leaves the decision to you
- **Idempotent.** Running it again refreshes the owned files and changes nothing else
- **Owned names only.** Existing files under the owned names (see "What this skill owns")
  are overwritten. Skills and agents with any other name are never touched or removed
- The copy itself never deletes. A file that a later version drops from a skill is removed
  only if Step 4 lists it by exact path; anything else stays until you uninstall and
  reinstall
- To uninstall, remove only the owned names (if you had your own agent or skill under one
  of these names before installing, it was overwritten then, and this removes it):
  ```bash
  for agent in orchestrator staff-engineer-planner software-engineer code-reviewer; do
      rm -f "$HOME/.claude/agents/$agent.md"
  done
  for skill in solo-surf robot-surf robot-surf-fan robot-surf-prompt check-surf prep-surf linear-surf; do
      rm -r "$HOME/.claude/skills/$skill"
  done
  ```
- To update: Re-run `/global-surf` after pulling latest changes
- The `/global-surf` skill itself is NOT copied (only needed in this repo)
- `/robot-surf-prompt` and `/solo-surf` use files from the robot-surf skill directory
  (`CORE.md`, `scripts/write-status.sh`), which is why the skills are installed together
- After installation, run `/check-surf` to verify all prerequisites
- For `/robot-surf`, you'll need the hosted Linear MCP connector: `claude mcp add --transport http --scope user linear https://mcp.linear.app/mcp`, then sign in via `/mcp` (OAuth in the browser; no API key is created or stored). Run `/prep-surf` to set this up
