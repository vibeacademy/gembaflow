# Memory Architecture — 3-Layer Institutional Knowledge

How Gemba Flow persists, retrieves, and shares knowledge across sessions without duplicating what Beads (`bd`), git, and Antigravity plugin rules already do better. For context-engineering principles behind keeping ambient token cost low, see [CONTEXT-OPTIMIZATIONS.md](CONTEXT-OPTIMIZATIONS.md).

---

## 1. The 3-Layer Model

Each type of durable knowledge lives in exactly one authoritative layer:

| Layer | Storage | Best For | Loaded When |
|-------|---------|----------|-------------|
| **1. Tracker state (`bd` + git)** | `.beads/embeddeddolt/` + git history | Tickets, epics, dependencies, review rulings (`bd note`), close provenance, shipped SHAs/PRs, and optional repo-local `bd remember` / `bd memories` for single-repo setups without Memory MCP | Queried on demand (`bd show`, `bd list --status=closed`, `git log`) |
| **2. Procedural rules** | `AGENTS.md`, plugin `rules/`, `skills/`, `docs/` | Deterministic conventions, SOPs, safety boundaries, and formatting preferences | Always loaded (`AGENTS.md`, `rules/`) or on demand (`skills/`, `docs/`) |
| **3. Shared Memory MCP (optional)** | Machine-local JSONL (`MEMORY_FILE_PATH` outside repo) | Cross-session / cross-repo `ReviewSuggestion` parking lot, `Pattern-*`, `Lesson-*`, `Decision-*`, `Trend-*`, and `Project-*` anchors | Zero ambient token cost; queried via `search_nodes` |

If a fact can be derived from `bd` or `git log`, do **not** copy it into Memory MCP. If a convention must hold reliably on every turn, promote it out of Memory MCP into `AGENTS.md` or plugin `rules/`.

---

## 2. Shared Graph Storage & Provenance Convention

Do **not** commit an unconfigured `"memory"` entry (`npx -y @modelcontextprotocol/server-memory` without `MEMORY_FILE_PATH`) into repo `.mcp.json`: `npx` cache upgrades can silently isolate or wipe the graph across sessions. Instead, configure Memory MCP **machine-locally** (for example, in a shared personal Antigravity plugin) with `MEMORY_FILE_PATH` pointing to a durable JSONL file outside this repository.

When multiple repositories (or harnesses such as Antigravity and Claude Code) share one graph, every newly created entity MUST follow these provenance rules:

1. **`search_nodes` first:** check whether an equivalent entity already exists before creating a duplicate.
2. **Origin stamp (`origin:`):** append a final observation at creation time: `origin: <repo> · YYYY-MM-DD · <writer>` (for example `origin: my-app · 2026-12-23 · /retro`).
3. **Project anchor (`originated_in`):** create a `Project-{repo}` entity (if not already present) and link every new entity to it via `create_relations` with `relationType: "originated_in"`. That keeps queries repo-scoped on a shared graph without entity-name collisions.

---

## 3. Canonical Memory MCP Entity Types

Consistent naming is critical because Memory MCP uses keyword search, not embeddings:

| Entity Type | Naming Convention | Example | Primary Writer / Lifecycle |
|-------------|-------------------|---------|----------------------------|
| `ReviewSuggestion` | `Suggestion-{domain}-{short-name}` | `Suggestion-p3-forbidden-secret-keys` | Orchestrator in `/deliver`, `/validate-epic`, `/review-pr` |
| `PatternDiscovered` | `Pattern-{domain}-{short-name}` | `Pattern-auth-jwt-refresh` | Orchestrator, `/retro` |
| `LessonLearned` | `Lesson-{domain}-{short-name}` | `Lesson-db-n-plus-one-fix` | Orchestrator, `/retro` |
| `FeatureDecision` | `Decision-{feature-name}` | `Decision-social-login` | Orchestrator, `/plan-iteration`, PM |
| `PrioritizationLogic` | `Prioritization-{epic-name}` | `Prioritization-onboarding-flow` | `agile-backlog-prioritizer` |
| `QualityTrend` | `Trend-{topic}` | `Trend-test-coverage-gaps` | `/retro`, orchestrator |
| `ReviewObservation` | `Review-PR-{pr-number}` | `Review-PR-150` | Legacy / optional PR-level note (archiveable > 60d) |
| `Project` | `Project-{repo-short-name}` | `Project-my-app` | Bootstrap / operator |

The `{domain}` segment uses lowercase kebab-case matching the subsystem or epic domain (e.g., `auth`, `db`, `ui`, `api`, `ci`, `docs`, `p3`). Keep entity names short search keys; place prose details in observations.

---

## 4. `ReviewSuggestion` Lifecycle

Full operational SOP: `.agents/plugins/gembaflow-flow/skills/project-memory/references/sop-review-suggestions-to-memory.md`.

- **Default toggle:** `.gembaflow-config.json` sets `"reviewSuggestionsTarget": "memory"` (`"memory" | "beads"`). When omitted or `"memory"` (and Memory MCP is available), non-blocking `polish`/`refactor` `DEFER` rulings from `/deliver` and non-blocking `Suggestions` from `pr-reviewer`/`epic-reviewer` are logged to Memory MCP instead of bloating `bd ready`. When `"beads"` or Memory MCP is unavailable, fall back to `bd create` / `/review-to-tickets`.
- **Mandatory bead exceptions:** `hardening`/security/data-integrity findings, stuck-bead deferred `ACTION`s, and suggestions recurring `>= 2` times across separate beads/PRs still become real backlog beads (`bd create`).
- **Mandatory paired status transition:** whenever closing, promoting, or dismissing a `ReviewSuggestion`, always call `delete_observations` to remove `"status: open"` **and** `add_observations` to append `"status: resolved:<id>"`, `"status: promoted:<bead-id>"`, or `"status: dismissed"`. Never leave `"status: open"` attached to a terminal status.
- **Read-back:** `/deliver` checks matching open `Suggestion-*` items before launching `bead-worker` (round 1, non-blocking context); `/retro` and `/plan-iteration` surface `2+`-hit or wave-aligned items for promotion; `/prune-memory` archives `resolved:*`, `promoted:*`, `dismissed`, and single-hit `polish` items older than 60 days.

---

## 5. Retired Legacy Mechanisms

The following earlier Gemba Flow memory mechanisms have been retired in favor of Beads, `/retro`, `/plan-iteration`, and Antigravity plugin rules (existing historical files and graph entities are never deleted automatically):

| Retired Mechanism | Superseded By | Migration / Retention Note |
|-------------------|---------------|----------------------------|
| `/log-session` & mandatory `reports/session-journals/` | `/retro` (`reports/retros/`), `/plan-iteration` (`reports/iterations/`), `bd`, transcripts | Removed via `.gembaflow-deprecations.json`; upstream `[downstream-report]` reflection moved to `/retro` Step 4. Existing `reports/session-journals/*.md` stay untouched as history. |
| `CompletedTicket-*` entities | `bd list --status=closed --json`, `bd show`, `git log` | No longer created or required. Legacy `CompletedTicket-*` entities remain grandfathered and archiveable in `/prune-memory`. |
| `/validate-memory` | Beads close provenance (`bd close --reason=...`) | Removed via `.gembaflow-deprecations.json`. |

---

## 6. Pruning & Maintenance

Run `/prune-memory` periodically (see [MAINTENANCE.md](MAINTENANCE.md)):

- **Archive candidates (confirm before deleting):** `ReviewSuggestion` (`resolved:*`, `promoted:*`, `dismissed`, or single-hit `polish` > 60d), `ReviewObservation` (> 60d), and legacy `CompletedTicket-*` (archiveable anytime in Beads repos).
- **Review candidates (flag `needs-review`, never auto-delete):** `ReviewSuggestion` (recurring `2+` or `hardening`), `PatternDiscovered`, `LessonLearned`, `FeatureDecision`, and `QualityTrend` older than 90 days. Promote stable, recurring rules into `AGENTS.md` or plugin `rules/`.
