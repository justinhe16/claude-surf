---
name: check-surf
description: Checks if all prerequisites are installed for /solo-surf and /robot-surf. Shows what's missing and how to fix it.
allowed-tools: Bash, Read
---

# Prerequisite Check for Claude-Surf

Checks all required tools and configurations for running /solo-surf and /robot-surf.

## Instructions

Run each check below and collect results. At the end, display a summary showing what's installed, what's missing, and how to fix it.

### Check 1: Git

```bash
git --version
```

- **Required for:** /solo-surf, /robot-surf
- **Pass:** Git is installed
- **Fail:** Git not found

### Check 2: Git Worktree Support

```bash
git worktree list 2>/dev/null
```

- **Required for:** /solo-surf, /robot-surf
- **Pass:** Command works (even if not in a repo)
- **Fail:** Git version too old (needs 2.5+)

### Check 3: GitHub CLI (gh)

```bash
gh --version
```

- **Required for:** /robot-surf (PR operations)
- **Pass:** gh is installed
- **Fail:** gh not found

### Check 4: GitHub CLI Authentication

```bash
gh auth status
```

- **Required for:** /robot-surf
- **Pass:** Logged in to github.com
- **Fail:** Not authenticated

### Check 5: Linear MCP Server

Check if the hosted Linear MCP connector is set up:
```bash
claude mcp list 2>/dev/null | grep -i linear
```

Also look at the tools available in this session: if Linear MCP tools are listed, the connector is working, however it was added (for example, as a connector on the user's Claude account).

- **Required for:** /robot-surf
- **Pass:** Linear tools are available in this session, or the hosted Linear MCP server is listed as connected
- **Fail:** No Linear MCP server configured, or one is listed but not connected (it needs authentication or failed to connect) — in that case the fix is to sign in with `/mcp`, not to add it again

A `linear` entry in `~/.mcp.json`, or a listed server whose URL ends in `/sse`, is not a pass on its own. Older setups wrote one there with an API key, pointing at Linear's retired `/sse` endpoint. Detect it without printing the file (it may hold the key):
```bash
grep -q "mcp.linear.app/sse" ~/.mcp.json 2>/dev/null && echo "Old Linear entry found in ~/.mcp.json"
```
If it's found, say so under MISSING ITEMS and recommend removing the entry and revoking the old key.

### Check 6: Terminal Apps (for /solo-surf)

Check which terminal apps are available:

```bash
# Hyper
[ -d "/Applications/Hyper.app" ] && echo "Hyper: installed" || echo "Hyper: not found"

# iTerm
[ -d "/Applications/iTerm.app" ] && echo "iTerm: installed" || echo "iTerm: not found"

# Terminal.app (always available on macOS)
[ -d "/Applications/Utilities/Terminal.app" ] && echo "Terminal: installed" || echo "Terminal: not found"
```

- **Required for:** /solo-surf
- **Pass:** At least one terminal app available
- **Fail:** No supported terminal found

### Check 7: Projects Directory

```bash
[ -d "$HOME/Projects" ] && echo "exists" || echo "not found"
```

- **Required for:** /solo-surf, /robot-surf (worktree location)
- **Pass:** Directory exists
- **Fail:** Directory doesn't exist (will be created automatically, but note it)

## Output Format

Display results in a clear table:

```
═══════════════════════════════════════════════════════════════
  CLAUDE-SURF PREREQUISITE CHECK
═══════════════════════════════════════════════════════════════

  TOOL/CONFIG              STATUS          REQUIRED FOR
  ─────────────────────────────────────────────────────────────
  Git                      ✓ Installed     solo-surf, robot-surf
  Git Worktree             ✓ Supported     solo-surf, robot-surf
  GitHub CLI (gh)          ✓ Installed     robot-surf
  GitHub Auth              ✓ Logged in     robot-surf
  Linear MCP Server        ✗ Missing       robot-surf
  Terminal App             ✓ Hyper         solo-surf
  Projects Directory       ✓ Exists        solo-surf, robot-surf

═══════════════════════════════════════════════════════════════
  SUMMARY
═══════════════════════════════════════════════════════════════

  /solo-surf:  ✓ Ready
  /robot-surf: ✗ Missing prerequisites

═══════════════════════════════════════════════════════════════
  MISSING ITEMS
═══════════════════════════════════════════════════════════════

  Linear MCP Server
  ─────────────────
  Robot-surf needs Linear MCP server to fetch ticket details.

  Setup instructions:

  1. Run /prep-surf to add the hosted Linear connector
     OR add it yourself:

     claude mcp add --transport http --scope user linear https://mcp.linear.app/mcp

  2. Sign in: run /mcp in Claude Code, select "linear", and
     approve access in the browser (OAuth).

  No API key is needed, and none should be stored in a file.

═══════════════════════════════════════════════════════════════
  NEXT STEPS
═══════════════════════════════════════════════════════════════

  Run /prep-surf to automatically install missing items.

═══════════════════════════════════════════════════════════════
```

## Notes

- Use ✓ for passing checks, ✗ for failing
- Group all missing items at the end with fix instructions
- Show which skills are ready vs blocked
- Always suggest /prep-surf at the end if anything is missing
