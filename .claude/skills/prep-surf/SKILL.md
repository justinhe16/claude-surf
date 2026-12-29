---
name: prep-surf
description: Installs and configures all prerequisites needed for /solo-surf and /robot-surf. Handles gh, Linear MCP server, directories, and more.
allowed-tools: Bash, Read, Write, Edit
---

# Prep Surf - Install All Prerequisites

Automatically installs and configures everything needed for /solo-surf and /robot-surf.

## Instructions

Run checks first, then install/configure missing items. Ask the user before making changes.

### Step 1: Check What's Already Installed

Run the same checks as /check-surf to identify what's missing:

```bash
# Git
git --version 2>/dev/null

# GitHub CLI
gh --version 2>/dev/null

# GitHub Auth
gh auth status 2>/dev/null

# Linear MCP Server (hosted connector)
claude mcp list 2>/dev/null | grep -i linear

# Projects directory
[ -d "$HOME/Projects" ] && echo "Projects dir exists"

# Homebrew (needed for installs)
brew --version 2>/dev/null
```

Also look at the tools available in this session. If Linear MCP tools are listed, the connector is already working — however it was added (for example, as a connector on the user's Claude account) — and only the old-setup check at the end of Step 4 still applies.

### Step 2: Report Findings and Confirm

Show the user what will be installed:

```
═══════════════════════════════════════════════════════════════
  PREP SURF BOARD
═══════════════════════════════════════════════════════════════

  The following items need to be installed/configured:

  [ ] GitHub CLI (gh)
  [ ] GitHub authentication
  [ ] Linear MCP server
  [ ] Projects directory

  Already installed:
  [✓] Git
  [✓] Homebrew

  Proceed with installation? (Will ask for confirmation at each step)
═══════════════════════════════════════════════════════════════
```

### Step 3: Install Missing Items

For each missing item, attempt to install:

#### Homebrew (if missing)

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

Note: This requires user interaction. If Homebrew is missing, instruct the user to install it manually first.

#### GitHub CLI

```bash
brew install gh
```

#### GitHub Authentication

```bash
gh auth login
```

Note: This is interactive. Run it and let the user complete the flow.

#### Projects Directory

```bash
mkdir -p "$HOME/Projects"
```

### Step 4: Set Up Linear MCP Server

This is REQUIRED for /robot-surf. Use Linear's hosted MCP server, which signs in with OAuth in the browser. There is no API key to create, paste, or store.

**If Linear tools are already available in the session** (for example, the user enabled the Linear connector on their Claude account): there is nothing to add or sign in to — go straight to the old-setup check at the end of this step.

Otherwise, add the server at user scope so it's available in every project:

```bash
claude mcp add --transport http --scope user linear https://mcp.linear.app/mcp
```

Then show the user how to sign in. This part is interactive — only they can complete it:

```
═══════════════════════════════════════════════════════════════
  LINEAR MCP SERVER SETUP
═══════════════════════════════════════════════════════════════

  Robot-surf requires Linear MCP server to fetch ticket details.

  The hosted Linear server has been added. To connect it to
  your Linear workspace:

  Step 1: Open the MCP menu
  ─────────────────────────────────────
  Run /mcp in Claude Code.
  (If "linear" isn't listed yet, restart Claude Code first.)

  Step 2: Sign in
  ───────────────────────
  Select "linear", choose Authenticate, and approve access
  in the browser window that opens.

  Nothing to copy or paste: sign-in is OAuth, and no API key
  is written to disk.

═══════════════════════════════════════════════════════════════
```

**Always check for an older setup**, whether or not anything was just added. Earlier versions of this skill wrote a Linear entry with an API key into `~/.mcp.json`. That setup no longer works — it points at Linear's retired `/sse` endpoint — but the key is still sitting in the file. Check for it without printing the file:

```bash
grep -q "mcp.linear.app/sse" ~/.mcp.json 2>/dev/null && echo "Old Linear entry found in ~/.mcp.json"
```

If it's there, tell the user, and recommend they remove the `linear` entry and revoke the old key in Linear's API settings. Offer to remove the entry for them; if they agree, leave every other MCP server in the file untouched. Never print, copy, or reuse the key.

### Step 5: Verify Installation

After all installations, run the checks again:

```bash
echo "Verifying installation..."

# Re-run all checks
git --version
gh --version
gh auth status
claude mcp list 2>/dev/null | grep -i linear && echo "Linear MCP: configured" || echo "Linear MCP: missing"
[ -d "$HOME/Projects" ] && echo "Projects directory: OK"
```

"Configured" means the server is added; it isn't signed in until the user finishes the `/mcp` step. Once they have, Linear tools appear in the session.

### Step 6: Final Report

```
═══════════════════════════════════════════════════════════════
  INSTALLATION COMPLETE
═══════════════════════════════════════════════════════════════

  Installed & Configured:
  ✓ GitHub CLI (gh)
  ✓ GitHub authentication
  ✓ Linear MCP server (hosted connector — sign in with /mcp)
  ✓ Projects directory

═══════════════════════════════════════════════════════════════
  VERIFICATION
═══════════════════════════════════════════════════════════════

  /solo-surf:  ✓ Ready
  /robot-surf: ✓ Ready

  You're all set! Try running:

    /solo-surf feature/test-branch
    /robot-surf ENG-123

═══════════════════════════════════════════════════════════════
  CONFIGURATION
═══════════════════════════════════════════════════════════════

  Linear MCP: hosted server at https://mcp.linear.app/mcp
  - Signs in with OAuth (run /mcp) — no API key stored on disk
  - Used by /robot-surf to fetch ticket details

═══════════════════════════════════════════════════════════════
```

If the user hasn't finished the Linear sign-in yet, show `/robot-surf` as waiting on that step instead of Ready.

## Error Handling

| Error | Resolution |
|-------|------------|
| Homebrew not installed | Provide install command, ask user to run manually |
| gh auth fails | Explain how to retry manually with `gh auth login` |
| Permission denied | Suggest fixing permissions or check file paths |
| `claude mcp add` says the server already exists | It's already added — go straight to the `/mcp` sign-in |
| Linear sign-in fails or has expired | Ask the user to run `/mcp`, select linear, and authenticate again |

## Notes

- Always ask before installing anything
- Interactive commands (gh auth, the Linear sign-in in `/mcp`) require user input
- Never ask the user for a Linear API key, and never write one to a file — the hosted connector signs in with OAuth
- The Linear MCP server uses the official remote server (no local dependencies)
- If something fails, continue with other items and report at end
