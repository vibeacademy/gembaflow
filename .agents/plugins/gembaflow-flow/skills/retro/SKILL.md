---
name: retro
description: "Run an evidence-backed Sailboat Retrospective (/retro) covering Goal/Vision, Wind, Anchor, and Rocks/Risks with two-pass human collaboration, an inline Sailboat diagram, ReviewSuggestion review, markdown report persistence, opt-in follow-ups, and voluntary upstream feedback reflection."
---

# /retro — Sailboat Retrospective

Facilitate a blameless, evidence-backed retrospective on an epic, pull request, sprint/batch, or incident using the **Agile Sailboat** model.

Arguments: `/retro [scope]` — `<epic-id>`, `#<pr>`, commit range, incident tag, or omit to target the most recently completed batch/session.

## The Sailboat Model

Structure every retrospective around five core artifacts:

1. **Goal / Vision (The Island):** Target outcome, acceptance criteria, before -> after metric deltas, and what actually reached shore vs stayed partial.
2. **Wind (Helping the Team):** Practices, harness mechanisms, tools, architectural choices, or decisions that accelerated delivery or caught bugs early.
3. **Anchor (Dragging Us Back):** Friction, rework rounds, brittle coupling, flaky tests, sandbox/environment snags, or unnecessary operator load.
4. **Rocks / Risks (Hazards Ahead):** Remaining technical debt, un-gated coverage gaps, deferred work, known-failure burn-down, or operational risks on the next voyage.
5. **Course Corrections (Concrete Actions):** Grouped by track — **Keep (Wind)**, **Cut (Anchor)**, and **Chart (Rocks)** — and always rendered as a single Markdown table (`| # | Track | Action | Suggested Destination |`) with destinations such as `backlog item`, `Memory MCP entity`, `repo rule/SOP`, or `upstream report`. Never split numbered lists across bold-label lines without blank lines (in CommonMark, only `1.` interrupts a paragraph; `2.`+ collapses inline).

## Two-Pass Collaborative Protocol

### Pass 1: Read-Only Evidence Draft

1. **Gather real signals before writing.** Inspect only the sources that apply to `[scope]`:
   - `git log` / diff stats, merged PRs, CI runs, `bd` issue state and `/deliver` review notes (the authoritative record of completed work).
   - Eval, test, or canary reports and any legacy `reports/session-journals/` files if present.
   - **Open `ReviewSuggestion` entities:** when Memory MCP is available, call `search_nodes` for `Suggestion-` scoped to `Project-<repo>` (`status: open`) and surface any `2+`-hit or wave-aligned items as candidates to promote to backlog beads (or resolve/dismiss).
   - Cite exact metrics, counts, SHAs, PRs, or file paths — never invent numbers or extrapolate uninspected logs.
2. **Respect repository communication rules.** If the workspace defines supervisor ergonomics or formatting rules (e.g., component/interface/metric framing instead of domain noise, no trailing `Result:` blocks, clickable `file://` and PR links), honor them.
3. **Keep signal density high.** Limit each of the four Sailboat sections to 3–6 crisp, evidence-backed bullets focused on systems, contracts, interfaces, and workflows rather than prose narrative.
4. **Render an inline Mermaid Sailboat diagram.** Use `flowchart LR` (supported everywhere) with four subgraphs (`Goal / Vision`, `Wind`, `Anchor`, `Rocks / Risks`) holding 2–4 short quoted labels each and directional flow into/against the boat. Never use HTML tags in labels or unsupported diagram types.
5. **Present the Pass 1 draft and pause.** Show:
   - **Quantitative Batch Snapshot** (scope, delivered items, review rounds/findings, key metric deltas, verification pass rates)
   - **Sailboat Diagram** (`mermaid`)
   - **Goal / Vision**, **Wind**, **Anchor**, and **Rocks / Risks**
   - **Open Review Suggestions** (from Memory MCP, if any)
   - **Proposed Course Corrections** rendered as a single Markdown table (`| # | Track | Action | Suggested Destination |`) with sequential numbers `1..N` and no emojis in table cells
   - Explicitly ask the operator to:
     - Challenge, reorder, trim, or add items (especially **human-side friction, steering clarity, or cognitive load** that repo logs cannot observe)
     - Confirm which numbered Course Corrections to lock and execute in Pass 2.
6. **Pass 1 is strictly read-only on the repo:** Do NOT create the report file, create tickets, or write Memory MCP entities until the operator responds for Pass 2.

### Pass 2: Lock, Persist, & Execute Opt-In Follow-Ups

1. **Incorporate operator feedback** directly into the four quadrants and Course Corrections (tagging operator-contributed points clearly).
2. **Persist the retrospective report** to `reports/retros/YYYY-MM-DD-<scope-slug>.md` (legacy reports may live under `reports/post-mortems/`; if a file already exists for that date and slug, append `-2`, `-3`, etc.). Include the Snapshot table, Mermaid diagram, finalized Goal/Wind/Anchor/Rocks sections, and Locked Course Corrections (with links to any created tickets/entities).
   - Respect branch rules: if currently on a protected `main` branch, leave the new report untracked as a ride-along for the next branch (or ask before opening a dedicated branch/PR). Never commit directly to `main`.
3. **Execute ONLY operator-confirmed follow-ups:**
   - **Backlog items:** File with the repo tracker (e.g., `bd create ... --no-inherit-labels` when `.beads/` exists).
   - **Memory MCP entities:** Search first with `search_nodes` before calling `create_entities`, use `LessonLearned` or `PatternDiscovered` (never `CompletedTicket`), and follow workspace provenance rules (`origin: <repo> · YYYY-MM-DD · /retro` as final observation + `originated_in` relation to `Project-<repo>`).
   - **`ReviewSuggestion` transitions (mandatory pair):** for every open `Suggestion-*` resolved, promoted, or dismissed in this retro, call `delete_observations` to remove `"status: open"` alongside `add_observations` appending `"status: resolved:<id>"`, `"status: promoted:<bead-id>"`, or `"status: dismissed"`. Never append a terminal status without deleting `"status: open"`.
   - **Rules / SOPs / Upstream reports:** Only draft or file what the operator explicitly approved.
4. **Optional Upstream-Feedback Reflection (`[downstream-report]`):**
   Surface framework-shaped findings that would benefit future downstream forks running Gemba Flow, and offer (one at a time) to file each via `/report-issue`. **Voluntary, default-quiet — no upstream issue is filed without explicit per-candidate operator confirmation.**

   **Skip this step silently (no header, no prompt) if any of the following holds:**
   - Environment variable `GEMBAFLOW_SKIP_UPSTREAM_FEEDBACK=true` is set (fork-level disable).
   - `/report-issue` is not installed in this fork (check: `.agents/plugins/gembaflow-flow/skills/report-issue/SKILL.md` absent OR `scripts/report-issue.sh` absent).
   - Pass 1/2 surfaced zero framework-shaped (upstream-worthy) findings.

   **When candidates exist:**
   - Filter: upstream-worthy items generalize beyond this fork's product domain or customer voice (framework mechanics, agent-spec patterns, sync/upgrade behavior, missing pre-flight checks, drain/epic workflow gaps).
   - Cap at **5 candidates per retro** (note any overflow in the retro report).
   - For each candidate, run a 60-day dedup check: `gh search issues --repo <upstream-from-.gembaflow-version> "<candidate-title-keywords>" --json number,title,state --limit 5`. If a `[downstream-report]` issue with a matching title exists from the last 60 days, mark it "already reported #N" and skip prompting.
   - Print `→ Step 4: Upstream-feedback reflection — N candidate(s) identified.` and prompt per candidate with `[yes / no / edit-first / skip-all-remaining]`:
     - **yes** — invoke `/report-issue` with the compressed `[downstream-report]` body below.
     - **no** — drop silently and continue.
     - **edit-first** — show the draft inline, apply revisions, then invoke `/report-issue`.
     - **skip-all-remaining** — stop prompting and finish cleanly.
   - Compressed `[downstream-report]` body template:

     ```markdown
     ## What surfaced

     {one-paragraph framing of the finding}

     ## Where this came from (this fork's retro)

     - Retro: {YYYY-MM-DD} ({reports/retros/...md})
     - Specific signal: {file path / bead / PR / retro-section reference}
     - Memory entity (if applicable): {Lesson-* or Pattern-* name}

     ## Why this is framework-shaped (not just fork-local)

     {one-paragraph rationale — what generalizes beyond this fork's specifics}

     ## Suggested upstream change shape

     {one-paragraph proposal — what file/skill/agent upstream might modify}

     ## Cross-links

     - Fork-side retro/PR: {URL}
     - Upstream issue this would address (if any): {gh search result}
     ```

   - **Non-blocking:** if `/report-issue` fails for one candidate (network, auth, etc.), report inline and continue; Step 4 never blocks `/retro` completion.
5. **Summarize clearly** with a clickable `file://` link to the saved report, exact IDs/links of created follow-ups, any `ReviewSuggestion` status transitions, and (if Step 4 ran) the count of upstream reports filed/declined/skipped.

## Guardrails

- **Blameless systems lens:** Diagnose missing guardrails, unclear contracts, test coupling, and process bottlenecks — never blame individuals or summarize diffs file-by-file.
- **No silent mutations:** Pass 1 never mutates code, tracker state, or Memory MCP; Pass 2 executes only confirmed actions.
- **Evidence-only claims:** Every metric, round count, failure count, or file citation must come directly from observed tool output in the current session.

## Shared Memory MCP Provenance

When creating Memory MCP entities in a shared graph, search first (`search_nodes`), append `origin: <repo> · YYYY-MM-DD · /retro` as the final observation, and add an `originated_in` relation to `Project-<repo>` (see `docs/MEMORY-ARCHITECTURE.md` § "Shared Graph Storage & Provenance Convention").
