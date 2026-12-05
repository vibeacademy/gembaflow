---
name: mockup
description: "Generate a throwaway-safe visual mockup (single-file HTML + machine-readable sidecar YAML) from the PRD, positioned between /bootstrap-product and /bootstrap-architecture"
---

## `/mockup` — PRD → Visual Decision Artifact

The mockup is a **decision artifact, not a deliverable**. It exists so the
operator can iterate on look/shape before any production code exists, and so
`/bootstrap-architecture` and `/bootstrap-agents` get a second input channel
(visual + structural signals) beyond the prose PRD. It is explicitly safe to
regenerate, discard, or hand-edit. Do not ship it to customers.

## Prerequisites

- `docs/PRODUCT-REQUIREMENTS.md` MUST exist. If missing, STOP with:
  "No PRD found. Run /bootstrap-product first — /mockup generates from the
  PRD, not from scratch." Do not generate anything.
- Optional enrichment inputs, read if present: `docs/JOBS-TO-BE-DONE.md`,
  `docs/POSITIONING-ANALYSIS.md`.

## Flags

| Flag | Effect |
|------|--------|
| `--style <name>` | One of the names in `.agents/plugins/gembaflow-flow/skills/mockup/references/templates/styles.json` (v1: `linear`, `notion`, `stripe`, `vercel`, `consumer-warm`). Skips the style question. |
| `--archetype <name>` | One of `dashboard`, `wizard`, `editor`, `marketplace`, `landing`. Skips the archetype question. |
| `--color <hex>` | Primary brand color; overrides the chosen style's `--primary` variable. Skips the color question. |
| `--inspiration <url-or-file>` | A reference. A local file path is read (screenshots allowed — use `read_file`). A URL is treated as **text context only — NEVER fetch it** (v1 rule). |
| `--a11y <none\|aa\|aaa>` | Sets the accessibility target. Skips the a11y question. |
| `--regenerate` | Overwrite existing `docs/mockups/` without prompting. Without this flag, if `docs/mockups/index.html` exists, ask before overwriting. |

## Process

### 1. Read and summarize

Read the PRD. Summarize what was detected in 2-3 lines before asking
anything, e.g.: "Detected: education/e-commerce web app, primary user is a
tech-adjacent learner, WCAG 2.1 AA intent, no i18n mentioned."

### 2. Clarifying questions (3-5, short)

Ask ONLY the questions not answered by flags, using the standard
one-question-at-a-time pattern (or ask_question where available):

1. Primary screen archetype: 1) Dashboard, 2) Wizard/onboarding,
   3) Editor/canvas, 4) Marketplace/list, 5) Marketing landing
2. Style direction: 1) linear (minimal/cool), 2) notion (warm/light),
   3) stripe (professional), 4) vercel (dark), 5) consumer-warm (friendly)
3. Brand color (hex, or skip for the style default)
4. Accessibility target: 1) best-effort, 2) WCAG AA, 3) WCAG AAA —
   pre-fill from the PRD's non-functional requirements if stated there
5. Internationalization: 1) single locale, 2) multi-locale planned,
   3) RTL support needed

Do NOT re-run the PRD interview. These five questions are the ceiling.

### 3. Load the skeleton and style

- Read `.agents/plugins/gembaflow-flow/skills/mockup/references/templates/<archetype>/skeleton.html`.
- Read `.agents/plugins/gembaflow-flow/skills/mockup/references/templates/styles.json`; extract the chosen style's
  `css_vars` block and `body_class`.
- If `--color` given, replace the style's `--primary` value with it.

### 4. Single fill pass (the generation contract)

In ONE pass, produce the filled HTML:

- Substitute the `/* <!-- mockup:style-vars --> */` marker in the skeleton's
  `<style>` block with the chosen style's CSS variables.
- Replace every `<!-- mockup:fill <key> -->` marker with product-specific
  content derived from the PRD. Per-key guidance:
  - `product-name` — the product's actual name
  - `primary-cta-label` — the action the PRD's core value proposition implies
  - `stats-row` (dashboard) — 3-5 metrics drawn from the PRD's success
    metrics, with plausible placeholder values
  - `table-columns` / `table-rows` (dashboard) — the PRD's core entities
  - `hero-headline` / `hero-subcopy` (landing) — the PRD's value proposition
    in the PRD's stated tone
  - `features` / `pricing-tiers` (landing) — MVP features / tiers from the PRD
  - `step-labels` / `form-fields` (wizard) — the PRD's primary user flow
  - `tree-items` / `properties-fields` (editor), `filter-groups` /
    `card-items` (marketplace) — domain objects from the PRD
  - `empty-state-copy` — friendly, in the PRD's tone
- Keep the skeleton's structure intact: do not add external dependencies,
  do not remove the semantic landmarks, do not strip the loading/empty/error
  state placeholders.
- Fill the metadata comments at the top of the file:
  `<!-- mockup:archetype <name> -->`, `<!-- mockup:primary-color <hex> -->`,
  `<!-- mockup:a11y-target <value> -->`, plus one
  `<!-- mockup:component <name> -->` comment per distinct component pattern
  used (card, table, modal, sidebar-nav, ...) and
  `<!-- mockup:state-needs <value> -->` if the PRD implies real-time or
  collaborative state.
- If `--inspiration` was given, weigh it as aesthetic context during the fill.

### 5. Emit the sidecar YAML (same pass, atomic with the HTML)

Write `docs/mockups/mockup.meta.yaml` conforming to
`.agents/plugins/gembaflow-flow/skills/mockup/references/SCHEMA.md` (`mockup_format_version: 1`). The YAML and the HTML
comment markers MUST agree — they are produced from the same inferences.
Derive `a11y_target`, `i18n`, `state_needs`, `data_viz`, `compliance_ui`
from the operator's answers plus the PRD; derive `components`, `navigation`,
`information_density`, and `architect_notes` from what you actually put in
the HTML.

### 6. Write outputs

| Path | Content |
|------|---------|
| `docs/mockups/index.html` | The filled mockup |
| `docs/mockups/mockup.meta.yaml` | The sidecar (schema v1) |
| `docs/mockups/README.md` | Static framing text (below) — write as-is, no LLM pass |

`docs/mockups/README.md` content:

```markdown
# Mockups

These files are **decision artifacts, not deliverables**. They exist to
ground architecture and agent-specialization decisions — do not ship them
to customers or investors.

- Regenerate freely: `/mockup` (add `--regenerate` to skip the overwrite prompt)
- Hand-editing `index.html` is fine; `mockup.meta.yaml` is the machine-readable
  contract read by `/bootstrap-architecture` and `/bootstrap-agents`
- Schema: see `SCHEMA.md`
- History: this directory is tracked by git — use git for versions
```

### 7. Hand off & Reaction Gate

Print the path to open (`open docs/mockups/index.html`) and a one-line recap
of the signals written to `docs/mockups/mockup.meta.yaml`.

**Pause for operator reaction before advancing:** Ask the operator to view the
mockup and react — what feels right, what is missing, or what should change.
Offer to iterate with `/mockup --regenerate` as many times as needed. Once they
approve moving on, hand off cleanly to `/bootstrap-architecture` (which reads
`docs/mockups/mockup.meta.yaml` alongside the PRD).

## Iteration model

Idempotent and cheap to re-run. Re-running overwrites `index.html` and
`mockup.meta.yaml` (subject to the `--regenerate` prompt rule). No versioned
copies — git is the history. Operators should feel zero friction running
this 5-10 times.

## Out of scope (v1 — decline politely if asked)

Multi-page click-throughs, interactive prototypes, mobile/responsive
breakpoints, dark-mode switching, Figma import/export, URL fetching for
`--inspiration`, component-library binding, mockup self-a11y audits,
`--variants N`.

### Output Format

Report with Progress Lines, then a Result Block:

```
→ Read PRD (detected: <one-line summary>)
→ Archetype: <name>, style: <name>
→ Generated index.html + mockup.meta.yaml + README.md

---

**Result:** Mockup generated
Open: docs/mockups/index.html
Signals: a11y=<v>, i18n=<v>, state_needs=<v>, data_viz=<v>
Next: /bootstrap-architecture
```
