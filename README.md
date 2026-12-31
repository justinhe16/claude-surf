
<img width="128" height="128" alt="claude_surf" src="https://github.com/user-attachments/assets/2bd0a8ad-6692-4ff7-b9ac-1f5ce13d2cc0" />

***

[![GitHub stars](https://img.shields.io/github/stars/justinhe16/claude-surf?style=social)](https://github.com/justinhe16/claude-surf/stargazers)
[![GitHub forks](https://img.shields.io/github/forks/justinhe16/claude-surf?style=social)](https://github.com/justinhe16/claude-surf/network/members)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![GitHub issues](https://img.shields.io/github/issues/justinhe16/claude-surf)](https://github.com/justinhe16/claude-surf/issues)
[![GitHub last commit](https://img.shields.io/github/last-commit/justinhe16/claude-surf)](https://github.com/justinhe16/claude-surf/commits/main)

Opinionated Claude Code agents, skills, and commands for autonomous software development integrating Claude's agentic features with Linear MCP + Git Worktrees.

## Quick Start

**CLI (Available Now):**

```bash
git clone git@github.com:justinhe16/claude-surf.git
cd claude-surf
claude
```

```
/check-surf      # check what's missing
/prep-surf       # install missing prerequisites
/global-surf     # install agents + skills globally
```

**Desktop App:**

Visual dashboard for managing worktrees - [download latest release](https://github.com/justinhe16/claude-surf/releases)

## Installation

### Desktop App

1. **Download** the latest release for your platform:
   - **macOS**: Download `Claude-Surf-x.x.x-arm64-mac.zip` (Apple Silicon) or `-x64-mac.zip` (Intel)
   - **Windows**: Download `Claude-Surf-Setup-x.x.x.exe`
   - **Linux**: Download `Claude-Surf-x.x.x.AppImage` or `.deb`

2. **Install**:

   **macOS**:
   ```bash
   # Extract the zip file (double-click or use unzip)

   # IMPORTANT: Remove quarantine attribute (required for unsigned apps)
   xattr -cr ~/Downloads/"Claude Surf.app"

   # Move to Applications folder
   mv ~/Downloads/"Claude Surf.app" /Applications/

   # Open the app
   open /Applications/"Claude Surf.app"
   ```

   **Windows**:
   - Run the `.exe` installer
   - Follow the installation wizard

   **Linux (AppImage)**:
   ```bash
   chmod +x Claude-Surf-*.AppImage
   ./Claude-Surf-*.AppImage
   ```

   **Linux (Debian/Ubuntu)**:
   ```bash
   sudo dpkg -i claude-surf-app_*.deb
   ```

**Note**: The macOS app is currently unsigned. macOS will block it unless you remove the quarantine attribute with the `xattr` command shown above.

## Usage

| Skill | Description |
|-------|-------------|
| `/check-surf` | Check if gh, Linear MCP server, etc. are installed |
| `/prep-surf` | Install missing prerequisites (gh, Linear MCP server, etc.) |
| `/global-surf` | Copy all agents and skills to `~/.claude/` for global use (never touches your `settings.json`) |
| `/solo-surf <branch> [terminal]` | Create git worktree + open new terminal with Claude |
| `/robot-surf <ticket-id>` | Autonomous: Linear ticket → planned implementation → PR with code review |
| `/robot-surf-prompt "task"` | Autonomous: Freeform task → planned implementation → PR with code review |

**Plan → fan:** `/linear-surf "feature"` plans a feature into one parent epic whose sub-issues are linked by `blockedBy`, then prints the `/robot-surf-fan <epic-id>` command that builds them all in dependency order.

**High-risk paths wait for you:** `/robot-surf-fan` never auto-merges a PR that touches migrations, auth, payments, CI/deploy config or env files (defaults; override per repo with a `.claude/high-risk-paths` glob list). It leaves the PR open and reports it under "Waiting for you", unless you pass `--allow-high-risk` for that run.

**Cleans up after itself:** once a PR merges, `/robot-surf` and `/robot-surf-fan` close out on their own. The Linear ticket goes to Done only if nothing is left after the merge; a ticket with post-merge steps (a deploy, a script run, a device or human check) goes back to Todo with a comment listing them. The parent closes once all its children are done, and the run's worktree and branches are removed. A worktree with uncommitted changes is kept and reported. Pass `--no-cleanup` to the fan to skip it.

---

## Agents & Skills

### Agents

Agents are specialized AI assistants that Claude can delegate work to. When you are under a `/solo-surf`, you can use any of these specific agents to help your work. 

| Agent | What it does |
|-------|--------------|
| **orchestrator** | Coordinates multi-step tasks, spawns other agents, manages iteration loops |
| **staff-engineer-planner** | Assesses task complexity, decides if planning is needed, surfaces architectural risks |
| **software-engineer** | Implements features, runs tests, creates PRs, monitors CI, fixes failures |
| **code-reviewer** | Reviews PRs for bugs, security issues, code quality; approves or requests changes |

### Skills

Skills are slash commands that teach Claude how to do specific workflows.

| Skill | What it does |
|-------|--------------|
| **check-surf** | Checks for git, gh CLI, Linear MCP server, terminal apps |
| **prep-surf** | Installs gh via Homebrew, configures Linear MCP server, handles auth |
| **global-surf** | Copies agents + skills to ~/.claude/ for use in any project. Only writes the agents and skills it owns; never overwrites `~/.claude/settings.json` (suggested permissions are printed for you to add) |
| **solo-surf** | Creates git worktree, copies .env files, opens terminal with Claude |
| **robot-surf** | Full automation: fetch Linear ticket → assess complexity → plan (if needed) → implement → PR → CI → code review → done |
| **robot-surf-prompt** | Full automation from freeform prompt: assess complexity → plan (if needed) → implement → PR → CI → code review → done. A thin wrapper over the same core as robot-surf |

### The Robot-Surf Loop

```
/robot-surf ENG-123  or  /robot-surf-prompt "task description"
       │
       ▼
┌──────────────────────────────────────────────┐
│  1. Fetch Linear ticket (or use prompt)      │
│  2. Create git worktree + branch             │
│  3. staff-engineer-planner assesses          │
│     ├─ SIMPLE → skip to step 5               │
│     └─ COMPLEX → continue to step 4          │
│  4. Plan agent creates implementation plan   │
│  5. software-engineer implements (with plan) │
│  6. Create PR, CI green, verify criteria     │
│  7. code-reviewer reviews                    │
│  8. If issues → back to step 5               │
│  9. Repeat until approved (max 3x)           │
│ 10. Report: "PR ready for review"            │
└──────────────────────────────────────────────┘
```

Both commands run one shared workflow, `.claude/skills/robot-surf/CORE.md`. `/robot-surf` resolves a Linear ticket into the core's inputs; `/robot-surf-prompt` turns a prompt into the same inputs. New branches start from the repo's default branch, which is detected (`origin/HEAD`, falling back to `gh repo view`) rather than assumed. The live status file the desktop app reads is written by one helper, `.claude/skills/robot-surf/scripts/write-status.sh`.

After CI is green and before code review, the core checks every acceptance criterion of the ticket and posts the table as a PR comment headed Verification: it runs the target repo's `.claude/skills/verify/SKILL.md` if there is one, and falls back to tests and reading the diff (saying `no verify skill in this repo`) if not.

---

## Customization

Agents live in `.claude/agents/` (project) or `~/.claude/agents/` (global).

```markdown
---
name: my-agent
description: When to use this agent
tools: Read, Edit, Write, Bash
model: sonnet
---

Your system prompt here...
```

---

## Structure

```
claude-surf/
├── .claude/
│   ├── agents/           # AI agents for delegated work
│   │   ├── orchestrator.md
│   │   ├── staff-engineer-planner.md
│   │   ├── software-engineer.md
│   │   └── code-reviewer.md
│   └── skills/           # Slash commands
│       ├── check-surf/
│       ├── prep-surf/
│       ├── global-surf/
│       ├── solo-surf/
│       ├── linear-surf/
│       ├── robot-surf/
│       │   ├── SKILL.md          # Linear ticket front end
│       │   ├── CORE.md           # shared workflow (robot-surf + robot-surf-prompt)
│       │   └── scripts/
│       │       └── write-status.sh   # writes the live status file
│       ├── robot-surf-prompt/    # thin wrapper over robot-surf/CORE.md
│       └── robot-surf-fan/
├── app/                  # Electron desktop app (WIP)
│   ├── src/
│   │   ├── main/         # Main process
│   │   ├── renderer/     # UI
│   │   └── shared/       # Shared code
│   └── package.json
└── README.md
```

## Deployment and Releases

### Creating a Release

1. **Test locally**
   ```bash
   cd app
   npm run dev     # Test the app works
   npm run build   # (Optional) Test the build works locally
   ```

2. **Commit your changes**
   ```bash
   git add .
   git commit -m "Your changes"
   git push
   ```

3. **Create and push a tag**
   ```bash
   git tag v1.0.0
   git push origin v1.0.0
   ```

4. **GitHub Actions builds automatically**
   - Builds for macOS, Windows, and Linux
   - Creates GitHub Release
   - Uploads installers (.dmg, .exe, .AppImage, .zip)
   - Monitor progress at: https://github.com/justinhe16/claude-surf/actions

5. **(Optional) Write release notes**
   - Go to https://github.com/justinhe16/claude-surf/releases
   - Edit the release and add notes about what's new

### Build Outputs

The GitHub Actions workflow produces:
- **macOS**: `.dmg` installer and `.zip`
- **Windows**: `.exe` installer and `.zip`
- **Linux**: `.AppImage` and `.deb` package

## License

MIT

## Author

Justin He
