# sop-review-suggestions-to-memory

Route non-blocking review suggestions to Memory MCP instead of automatically creating backlog beads (default when `.gembaflow-config.json` sets `"reviewSuggestionsTarget": "memory"` or omits the field). Keep real beads for security/correctness hardening, stuck-bead deferred `ACTION` items, and suggestions that recur across 2+ reviews.

**Why:** Auto-creating a backlog bead for every minor polish or refactoring suggestion bloats `bd list` and `bd ready` with low-priority noise. Logging them as topic-keyed Memory MCP entities preserves the signal, lets `/deliver` surface relevant cleanup while a worker is already touching those files, and lets `/retro` and `/plan-iteration` promote only patterns that prove recurring value.

## Configuration Toggle (`.gembaflow-config.json`)

- `"reviewSuggestionsTarget": "memory"` *(default)* — log non-blocking `polish`/`refactor` `DEFER` rulings and reviewer `Suggestions` to Memory MCP using the schema below. If Memory MCP is not configured or unreachable, fall back cleanly to `bd create` (or a `bd note` when the finding is pure polish and you want zero tracker noise).
- `"reviewSuggestionsTarget": "beads"` — bypass Memory MCP logging and auto-file backlog beads via `bd create` (in `/deliver` Step 2d) and `/review-to-tickets <PR>` (in trunk mode).

## Routing Policy

1. **Log to Memory MCP (default for non-blocking suggestions):**
   - `DEFER` rulings from `/deliver` (round 1–3 local adjudication) categorized as `polish` or `refactor`.
   - Non-blocking `Suggestions` from `pr-reviewer` (trunk mode) or `epic-reviewer` (`/validate-epic` full mode) categorized as `polish` or `refactor`.
   - Record the Memory MCP entity name(s) in the bead note (`bd note`) rather than running `bd create` or auto-running `/review-to-tickets`. Keep `/review-to-tickets <PR>` solely as an explicit manual escape hatch (or when `"reviewSuggestionsTarget": "beads"`).
2. **Still create real backlog beads (`bd create`) for:**
   - **Hardening / security / data-integrity findings** (`category: hardening`) where skipping a tracked ticket creates risk.
   - **Stuck-bead deferred `ACTION`s** when the operator picks "Commit as-is, defer the rest" after round 3 in `/deliver`.
   - **Recurring suggestions (`>= 2` hits):** when a logged `Suggestion-*` entity receives a second occurrence from a separate bead or PR, promote it to a backlog bead via `bd create` (citing every observed source), call `delete_observations` to remove `"status: open"`, and call `add_observations` to append `"status: promoted:<bead-id>"` to the Memory MCP entity.
3. **`/goal` `2+ DEFERs` escalation semantics vs non-blocking Memory MCP deferrals:**
   - Non-blocking `polish`, `refactor`, or WCAG AAA `DEFER` rulings (and non-blocking reviewer `Suggestions`) routed solely to Memory MCP under this SOP do **not** trigger a `/goal` `2+ DEFERs` stop or escalation.
   - A `/goal` `2+ DEFERs` stop/escalation applies **only** when `DEFER` items require filing real backlog beads via `bd create` (e.g., `category: hardening`, `2+` recurrence promotions, stuck-bead deferred `ACTION`s, or security / WCAG AA scope).

## Canonical Entity Schema (Orchestrator-Only Writes)

Subagents (`bead-reviewer`, `review-adjudicator`, `pr-reviewer`, `epic-reviewer`) do not hold Memory MCP write tools. The main-session orchestrator performs all writes on their behalf:

- **Entity name:** `Suggestion-<domain>-<short-name>` (lowercase kebab-case, e.g., `Suggestion-p3-forbidden-secret-keys`). Keep names short and predictable for keyword search.
- **Entity type:** `ReviewSuggestion`.
- **Write procedure:**
  1. **Search first:** call `search_nodes` using `<domain>` and key terms from the suggestion or file path. If Memory MCP is unavailable, fall back to `bd create` (or record in `bd note`) and mention the fallback in the summary.
  2. **Deduplicate / bump recurrence:** if an open `Suggestion-*` entity scoped to `Project-<repo>` already covers the same smell or module issue, call `add_observations` to append the new `source:` and `detail:` observations (do not create a duplicate entity). If this is the 2nd+ distinct bead/PR hitting the same issue, promote it to a backlog bead via `bd create`, call `delete_observations` to remove `"status: open"`, and call `add_observations` to append `"status: promoted:<bead-id>"`.
  3. **Otherwise create:** call `create_entities` with:
     - `status: open` *(later replaced via `delete_observations` removing `"status: open"` alongside `add_observations` adding `"status: resolved:<id>"`, `"status: promoted:<bead-id>"`, or `"status: dismissed"`)*
     - `category: polish | refactor | hardening`
     - `files: <comma-separated repo paths>`
     - `source: <bead-id or PR #N> (<commit sha or review comment URL>)`
     - `detail: <1-2 sentence concrete finding>`
     - `origin: <repo> · YYYY-MM-DD · </deliver | /validate-epic | /review-pr>`
  4. **Link project anchor:** call `create_relations` from `Suggestion-<domain>-<short-name>` to `Project-<repo>` with `relationType: "originated_in"`.
  5. **Close / resolve transition (mandatory pair):** whenever closing or resolving any `ReviewSuggestion`, always call `delete_observations` to remove `"status: open"` alongside `add_observations` appending `"status: resolved:<id>"`, `"status: promoted:<bead-id>"`, or `"status: dismissed"`. Never append a terminal status without deleting `"status: open"`, so `"status: open"` queries never return stale resolved entities.

## Read-Back & Lifecycle

- **`/deliver` (round 1 pre-worker):** before launching `bead-worker`, call `search_nodes` for `Suggestion-` or the touched domain/paths and pass any matching `status: open` `Project-<repo>` entities as optional, non-blocking "while you're in this file" context. If the worker addresses one cleanly, close it by calling `delete_observations` (removing `"status: open"`) alongside `add_observations` (`"status: resolved:<id>"`, or `"status: promoted:<bead-id>"` if linked to a bead).
- **`/retro` and `/plan-iteration` (Pass 1):** query `search_nodes` for `Suggestion-` scoped to `Project-<repo>` (`status: open`), surface `2+`-hit or wave-aligned items as candidates to promote to beads, and for every resolved, promoted, or dismissed outcome call `delete_observations` (removing `"status: open"`) alongside `add_observations` (`"status: resolved:<id>"`, `"status: promoted:<bead-id>"`, or `"status: dismissed"`).
- **`/prune-memory`:** treat `resolved:*`, `promoted:*`, `dismissed`, and single-hit `polish` suggestions older than 60 days as episodic archive candidates, and recurring (`2+`) or `hardening` suggestions older than 90 days as semantic review candidates.
