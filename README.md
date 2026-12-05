<!-- FRAMEWORK:START -->
# Gemba Flow

[![License: BSL 1.1](https://img.shields.io/badge/License-BSL_1.1-blue.svg)](LICENSE) [![Version](https://img.shields.io/badge/version-0.1.0-green.svg)](.gembaflow-version) [![Use this template](https://img.shields.io/badge/Use_this-template-2ea44f)](https://github.com/vibeacademy/gembaflow/generate)

An Antigravity project template that bootstraps a complete agile development workflow with specialized AI agents.

## Why This Exists

In lean manufacturing, a **gemba walk** is when a manager goes to the
factory floor to observe work as it actually happens — not through
reports or dashboards, but firsthand. The word *gemba* (現場) means "the
actual place." You cannot improve a process you have not seen. You
cannot catch problems from a summary.

Gemba Flow applies the same principle to AI-assisted development. When
agents write code on your behalf, you are the factory manager. If you
are not observing the work as it actually happens, you cannot be a
responsible supervisor — and you expose yourself to risks you cannot
see.

Every practice in this template exists to keep your observation loop
tight:

- **Short-lived branches** so changes are small enough to actually read
- **Structured commit messages** so you can scan the history at a glance
- **Preview environments** so you can see what the change looks like live
- **CI checks** so quality is verified before you even look at the PR
- **Small, focused pull requests** so reviewing is a gemba walk through
  the actual work — not a rubber stamp on a 2,000-line report

A 2,000-line diff is not a gemba walk. It is a report you will skim and
approve because reviewing it properly is too expensive. That is where
risk hides. The specific intent of this template is to make it easy for
human supervisors to walk the *gemba*.

## Quickstart (Codespaces, ~15 minutes)

The fastest path from zero to a working agent team — no local installs,
works from any browser:

1. **Use This Template** — click the badge above and create your repo.
2. **Open a Codespace** (or open locally in Antigravity) — tools, Antigravity
   plugin config, and the beads tracker arrive ready to use.
3. **Run `/bootstrap` in Antigravity** — answer the questionnaire (with an
   optional `/mockup` reaction gate before architecture); you end with a PRD,
   architecture, specialized agents, and a Ready queue.

**[Read the full Quickstart →](./docs/QUICKSTART.md)**

Prefer a terminal-first setup (or can't use Codespaces)? The classic
path lives in [docs/GETTING-STARTED.md](./docs/GETTING-STARTED.md).

## What This Is

Gemba Flow provides a team of AI agents that work together to manage your software project:

| Agent | Role |
|-------|------|
| Product Manager | Strategy, vision, go/no-go decisions |
| Product Owner | Backlog management, ticket quality |
| Ticket Worker | Implementation, PRs |
| PR Reviewer | Code review, quality gate |
| Quality Engineer | Test planning, validation |
| System Architect | Design guidance, patterns |
| DevOps Engineer | Deployment, infrastructure, previews |

The agents hand off work to each other through a structured workflow, with humans making final merge decisions.

### What This Does NOT Include

Gemba Flow is a **workflow template**, not a full application. You provide:

- **Your application code** — the template ships a minimal starter app; you replace it with your own
- **Your database** — Supabase is recommended and documented, but you choose your data layer
- **Your deployment platform** — Render is the default, but Vercel, Railway, and Cloudflare are documented alternatives
- **Your domain logic** — agents help you build, but you define what to build

## Prerequisites

- [Claude Code](https://claude.ai/code) CLI installed
- GitHub repository with project board
- Node.js 18+ (for MCP servers: memory, sequential-thinking)

## How It Works: Progressive Refinement

Gemba Flow uses **progressive refinement** - each phase builds context that makes subsequent phases more focused and effective.

```
Phase 1: Product Definition
    |
    | Creates: PRODUCT-REQUIREMENTS.md
    | Unlocks: Product context for all agents
    v
Optional Gate: Visual Mockup (/mockup)
    |
    | Creates: docs/mockups/index.html + mockup.meta.yaml
    | Human reacts before architecture decisions lock in
    v
Phase 2: Technical Architecture
    |
    | Creates: TECHNICAL-ARCHITECTURE.md
    | Unlocks: Tech stack context, coding standards
    v
Phase 3: Agent Specialization
    |
    | Updates: Agent configs with project context
    | Unlocks: Project-specific agent behavior
    v
Phase 4: Workflow Activation
    |
    | Creates: GitHub board, branch protection
    | Unlocks: Full agent workflow
    v
Ready for Development
```

### Why Progressive Refinement?

Generic agents produce generic results. By building context progressively:

1. **Product Manager** creates PRD → agents understand *what* we're building
2. **System Architect** creates tech architecture → agents understand *how* we're building
3. **Agents get specialized** → agents give project-specific guidance
4. **Workflow activates** → agents can execute with full context

## Quick Start

```bash
./bootstrap.sh
```

The interactive wizard walks you through four phases: product definition,
technical architecture, agent specialization, and workflow activation.

For step-by-step instructions, see
[docs/GETTING-STARTED.md](./docs/GETTING-STARTED.md).

## After Bootstrap

Once bootstrap is complete, use the standard workflow:

```bash
# Daily development
/sprint-status          # Check board health
/work-ticket            # Pick up next ticket
/review-pr              # Review pending PRs

# Planning
/groom-backlog          # Manage backlog
/check-milestone        # Track progress

# Decisions
/evaluate-feature       # Assess feature requests
/release-decision       # Go/no-go for releases
/architect-review       # Design guidance

# Feedback
/report-issue           # Report issues to upstream template maintainers
```

Use `/report-issue` to send structured bug reports or suggestions back to the
upstream Gemba Flow maintainers. This creates a feedback loop that helps improve
the framework for everyone. See [`.agents/plugins/gembaflow-flow/skills/report-issue/SKILL.md`](.agents/plugins/gembaflow-flow/skills/report-issue/SKILL.md) for details.

## Project Structure

```
your-project/
├── .agents/plugins/gembaflow-flow/
│   ├── plugin.json             # Plugin manifest (v2.0.0)
│   ├── hooks.json              # Antigravity lifecycle hooks
│   ├── agents/                 # Subagent definitions (16 specialists)
│   │   ├── agile-product-manager.md
│   │   ├── agile-backlog-prioritizer.md
│   │   ├── github-ticket-worker.md
│   │   ├── bead-worker.md
│   │   ├── pr-reviewer.md
│   │   ├── epic-reviewer.md
│   │   ├── quality-engineer.md
│   │   ├── system-architect.md
│   │   └── ...
│   ├── skills/                 # Slash commands & skills
│   │   ├── bootstrap-product/SKILL.md
│   │   ├── bootstrap-architecture/SKILL.md
│   │   ├── bootstrap-agents/SKILL.md
│   │   ├── bootstrap-workflow/SKILL.md
│   │   ├── groom-backlog/SKILL.md
│   │   ├── work-ticket/SKILL.md
│   │   ├── deliver/SKILL.md
│   │   ├── validate-epic/SKILL.md
│   │   └── ...
│   ├── hooks/                  # Safety guard, account router, bd hooks
│   ├── rules/AGENTS.md         # Framework workspace rules
│   └── workflows/              # Dynamic Python workflows
├── docs/
│   ├── PRODUCT-REQUIREMENTS.md # Created in Phase 1
│   ├── PRODUCT-ROADMAP.md      # Created in Phase 1
│   └── TECHNICAL-ARCHITECTURE.md # Created in Phase 2
├── AGENTS.md                   # Project configuration & rules
├── bootstrap.sh                # Bootstrap wizard
└── README.md                   # This file
```

## Requirements

### Trunk-Based Development (Required)

This template **requires** trunk-based development:
- `main` branch is protected
- All work on feature branches
- All changes via pull requests
- Human performs final merge

The agent workflow depends on this structure. See [docs/BRANCHING-STRATEGY.md](./docs/BRANCHING-STRATEGY.md) for the reasoning and [AGENTS.md](./AGENTS.md) for the rules.

### GitHub Configuration

You'll need:
- A GitHub repository
- Permission to create project boards
- Permission to configure branch protection
- GitHub accounts authenticated via `gh auth login`

#### Authenticating with GitHub

Gemba Flow uses the `gh` CLI for all GitHub operations. Authenticate
each account (human + bot accounts) using the `gh` keyring:

```bash
gh auth login          # Human account (for merging PRs)
gh auth login          # Worker bot account (for creating PRs)
gh auth login          # Reviewer bot account (for reviewing PRs)
```

Each account needs a PAT with these permissions:

| Permission | Access Level | Why Needed |
|------------|--------------|------------|
| Contents | Read and write | Create branches, push commits |
| Issues | Read and write | Create/update tickets |
| Pull requests | Read and write | Create PRs, add comments |
| Projects | Read and write | Manage project board columns |
| Metadata | Read-only | Required for API access |

The bootstrap wizard walks you through this. See
[docs/GETTING-STARTED.md](./docs/GETTING-STARTED.md#step-2-set-up-github-access)
for detailed setup options.

### MCP Servers

Claude Code uses MCP (Model Context Protocol) servers for agent memory
and structured reasoning. GitHub operations use the `gh` CLI instead.

| Server | Package | Required | Purpose |
|--------|---------|----------|---------|
| `memory` | `@modelcontextprotocol/server-memory` | Yes | Persistent agent context across sessions |
| `sequential-thinking` | `@modelcontextprotocol/server-sequential-thinking` | Recommended | Structured multi-step reasoning |

Setup differs depending on how you run Claude Code:

#### Option A: Terminal CLI

The bootstrap wizard creates `.mcp.json` automatically, but you can also
create it manually in your project root:

```json
{
  "mcpServers": {
    "memory": {
      "command": "npx",
      "args": ["-y", "@modelcontextprotocol/server-memory"]
    },
    "sequential-thinking": {
      "command": "npx",
      "args": ["-y", "@modelcontextprotocol/server-sequential-thinking"]
    }
  }
}
```

#### Option B: Claude Desktop app

The desktop app does **not** read `.mcp.json` from your project. Instead,
add the same `mcpServers` block to your desktop config file:

- **macOS:** `~/Library/Application Support/Claude/claude_desktop_config.json`
- **Windows:** `%APPDATA%\Claude\claude_desktop_config.json`

If the file already exists, merge the `mcpServers` entries into it. If
it doesn't exist, create it with the same JSON shown above.

> **Note:** MCP servers configured in the desktop app and in the CLI are
> independent. If you use both, configure servers in both places.

#### Verifying MCP

In any Claude Code session (terminal or desktop), run `/mcp` to confirm
servers are connected.

## Customization

### Adding Project-Specific Context

After bootstrap, you can further refine agents by editing their definitions in `.agents/plugins/gembaflow-flow/agents/`. Look for `<!-- TEMPLATE: ... -->` comments indicating where to add project-specific context.

### Adding Custom Skills

Create new skill folders (`<name>/SKILL.md`) in `.agents/plugins/gembaflow-flow/skills/` following the existing patterns.

### Extending the Workflow

The agent workflow can be extended by:
1. Adding new agents in `.agents/plugins/gembaflow-flow/agents/`
2. Creating skills that invoke them
3. Updating `AGENTS.md` with new handoff protocols

## Philosophy

### Quality of Internal Deliverables

The core assumption is: **quality of internal deliverables drives final product quality**.

- Good PRD → Good architecture decisions
- Good tickets → Good implementations
- Good reviews → Good merges
- Good tests → Confident releases

Each agent is accountable for the quality of their outputs.

### Agents as Team Members

Treat agents as team members with specific roles:
- They have expertise (defined in their config)
- They have boundaries (what they can/cannot do)
- They hand off work (via project board)
- They need context (provided progressively)

### Human in the Loop

Humans remain in control of:
- Final merge decisions
- Release approvals
- Strategic pivots
- Conflict resolution

Agents provide recommendations; humans make decisions.

### Scope Lock

Scope lock is a formal checkpoint that signals MVP scope is finalized and development can begin with confidence.

**Criteria for Scope Lock:**

| Criteria | Locked | Not Locked |
|----------|--------|------------|
| Feature list | Fixed: "We're building A, B, C" | Fluid: "Maybe C or D" |
| Acceptance criteria | Each feature has testable conditions | Features are vague ideas |
| Open questions | Major decisions resolved | "TBD" items remain |
| Change process | Adding scope requires trade-offs | "Let's add that too" |
| Timeline | Dates based on defined scope | Dates slide with scope |

**When to Lock:**
- After PRD is complete (`/bootstrap-product`)
- After technical feasibility confirmed (`/bootstrap-architecture`)
- After backlog has tickets for all MVP features (`/groom-backlog`)
- Before significant development begins

**Why Lock Matters:**
- **Engineering** can commit to realistic timelines
- **Stakeholders** are aligned on what "done" means
- **Scope creep** becomes visible (requires unlocking)

**Run `/lock-scope` to:**
1. Verify all lock criteria are met
2. Document the locked scope
3. Create `docs/SCOPE-LOCK.md` as the contract

## Troubleshooting

### Bootstrap Issues

**"Phase X requires Phase Y to be complete"**
- Run phases in order: Product → Architecture → Agents → Workflow

**"GitHub token not configured"**
- Set `GITHUB_TOKEN` environment variable or authenticate via `gh auth login`

### Workflow Issues

**"Ready column is empty"**
- Run `/groom-backlog` to populate from backlog

**"Agent doesn't have project context"**
- Ensure you completed Phase 3 (Agent Specialization)
- Check agent configs for project-specific sections

**"PR reviewer can't find PRs"**
- Ensure tickets are moved to "In Review" column
- Check that PRs are linked to issues

## Upgrading

To pull the latest framework changes into your fork, run `/upgrade` from
a Claude Code session in the fork's repo root. See
[`docs/UPGRADING.md`](docs/UPGRADING.md) for the full guide, including a
one-time workaround for forks bootstrapped on **v1.0.x** (pre-rebrand)
that crashes on the first `/upgrade` due to a missing `curl -L` flag.

## Contributing

This is a template project. To contribute:
1. Fork the repository
2. Make improvements to agent definitions or commands
3. Submit PR with clear description of changes

## Attribution

Built with [Gemba Flow](https://github.com/vibeacademy/gembaflow) by
[VibeAcademy](https://vibeacademy.com).
## License

Business Source License 1.1 — see [LICENSE](LICENSE) for full terms.

You may use Gemba Flow for any purpose, including production use, except
for offering a commercial product that competes with Gemba Flow (a
developer workflow automation framework). On 2029-03-06, this version
converts to the Apache License 2.0.
<!-- FRAMEWORK:END -->
