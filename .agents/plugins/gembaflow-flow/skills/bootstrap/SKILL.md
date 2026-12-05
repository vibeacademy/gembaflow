---
name: bootstrap
description: "Orchestrate the bootstrap flow (env → product → optional mockup → architecture → agents → workflow) end-to-end"
---

## Bootstrap Orchestrator

Run the per-phase `/bootstrap-product`, optional `/mockup` reaction gate,
`/bootstrap-architecture`, `/bootstrap-agents`, and `/bootstrap-workflow`
slash commands in sequence, skipping phases that are already complete. Replaces
the `bootstrap.sh` "press Enter when Phase N is complete" terminal+IDE two-pane
dance for the happy path; the terminal entrypoint remains available for
operators who prefer it.

## Audience and trigger model

The reader is a brand-new fork operator (often a workshop participant) who
has just opened a Codespace or local workspace on a fresh fork. When using
Codespaces, `scripts/codespace-postcreate.sh` has already handled phase 0
(env setup): git identity is set, `.gembaflow-version` is stamped, `.mcp.json`
is written, and `.gembaflow-config.json` carries `solo_mode: true`. The
operator opens Antigravity and types `/bootstrap`.

## Idempotency contract

**Primary signal:** the `.gembaflow-meta/.bootstrap-status` (creating `.gembaflow-meta/` if needed) file (`bootstrap.sh:22`
writes phase markers like `phase1:complete` here; the slash command reads
and writes the same file so the two entrypoints interoperate).

**Fallback signal:** artifact existence (`docs/PRODUCT-REQUIREMENTS.md`,
`docs/TECHNICAL-ARCHITECTURE.md`, etc.). Used only when the status file is
missing or partial.

**Write contract:** after each successful per-phase invocation, append
`phaseN:complete` to `.gembaflow-meta/.bootstrap-status` (creating `.gembaflow-meta/` if needed) (one line per marker; no
deduplication needed — `grep -q "^phaseN:complete$"` is the only consumer).

## Instructions for the Agent

### Step 1 — Preflight

#### 1a. Status-file check (already-bootstrapped gate)

Read `.gembaflow-meta/.bootstrap-status` (creating `.gembaflow-meta/` if needed) if it exists. Count the `^phase[0-4]:complete$`
markers present.

- If **all 5 markers** are present (phases 0 through 4): print
  `→ Already bootstrapped on <installedAt from .gembaflow-version>; re-run with --force to redo.`
  and exit cleanly. Do not run any phase. Exception: if
  `.gembaflow-bootstrap-complete` is missing at the repo root (fork
  bootstrapped before the completion marker shipped), backfill it first by
  running Step 5b's `bash scripts/lib/bootstrap-marker.sh`, then exit.
- If markers 1-4 are all present but `phase0:complete` is missing
  (Codespaces case — the postCreate script doesn't write phase0): append
  `phase0:complete` to the status file, then print the "already
  bootstrapped" message above and exit.
- Otherwise, continue to step 1b.

#### 1b. `gh auth status` with token redaction

Run `gh auth status` and pipe output through:

```bash
gh auth status 2>&1 | sed -E 's/gh[oprsu]_[A-Za-z0-9_]+/[redacted token]/g'
```

Display the redacted output. The redactor masks any `gho_*`, `ghp_*`,
`ghs_*`, `ghu_*`, or `ghr_*` token prefix in case the operator screen-shares
during a workshop demo.

If `gh auth status` exits non-zero (no authenticated account), STOP with:
`→ gh is not authenticated. Run 'gh auth login' first, then re-invoke /bootstrap.`

#### 1c. Verify `.gembaflow-version` exists

If `.gembaflow-version` is missing, STOP with:
`→ .gembaflow-version not found — this directory is not a Gemba Flow fork. Re-template from vibeacademy/gembaflow.`

#### 1d. Read `.gembaflow-config.json` + multi-bot secrets check

Read `solo_mode` from `.gembaflow-config.json` (default `true` in Codespaces
— `scripts/codespace-postcreate.sh` writes this). Apply this table:

| `solo_mode` value | Secrets present? | Action |
|---|---|---|
| `true` (or field absent) | n/a | Proceed in **solo mode**. Note in closing summary. |
| `false` | both `GEMBAFLOW_WORKER_TOKEN` and `GEMBAFLOW_REVIEWER_TOKEN` present | Proceed in **multi-bot mode**. Note in closing summary. |
| `false` | either secret missing | **STOP** with the actionable error below. Do NOT silently downgrade to solo mode — the operator explicitly set `solo_mode: false`. |

The actionable error on the missing-secrets path:

```
→ Multi-bot mode is configured (.gembaflow-config.json: solo_mode: false)
  but one or both Codespaces secrets are missing:

    GEMBAFLOW_WORKER_TOKEN  : <present|MISSING>
    GEMBAFLOW_REVIEWER_TOKEN: <present|MISSING>

  Set the missing secret(s) at:
    https://github.com/settings/codespaces

  Then wait 1-2 minutes for propagation, restart this Codespace via
  the Codespaces menu, and re-invoke /bootstrap.

  See docs/codespaces-secrets.md for fine-grained PAT scopes, rotation
  discipline, and blast-radius guidance.
```

Substitute the actual `<present|MISSING>` values from the env check so
the operator sees which specific secret needs setting.

Also read the `workshop` block from `.gembaflow-config.json`
(same file, same read):

| `workshop.enabled` value | Action |
|---|---|
| `true` | Proceed in **workshop mode** for the cohort in `workshop.cohort`. Phases 1–2 take the workshop shortcuts (see the per-phase commands); note the mode + cohort in the preflight line and closing summary. |
| `false`, absent, or block absent | Normal behavior — workshop mode contributes **zero** behavior change. Do not mention it in output. |

Workshop mode composes with solo/multi-bot mode; it does not replace it.
See `docs/PLATFORM-GUIDE.md` § "Workshop mode" for what the mode changes.

#### 1e. Mark phase0 complete

Append `phase0:complete` to `.gembaflow-meta/.bootstrap-status` (creating `.gembaflow-meta/` if needed) if not already present.
Create the file (with `mkdir -p .gembaflow-meta` first) if it doesn't exist.

Also append `started:<ISO8601 UTC now>` (e.g. `started:2026-10-17T14:03:00Z`)
if no `started:` line is present yet. The Phase-4 completion marker derives
`duration_seconds` from this line (`scripts/lib/bootstrap-marker.sh`). Extra
lines in the status file are safe — `grep -q "^phaseN:complete$"` is the only
phase consumer.

### Step 2 — Phase 1 (Product Definition)

Check both signals:

- Status: `grep -q "^phase1:complete$" .gembaflow-meta/.bootstrap-status` exits 0
- Artifact: `docs/PRODUCT-REQUIREMENTS.md` exists

If **both** are present, skip with `→ Phase 1 already complete; skipping /bootstrap-product.`

Otherwise, invoke `/bootstrap-product` (the existing per-phase command). On
successful completion (the command's own DoD is met — `docs/PRODUCT-REQUIREMENTS.md`
and `docs/PRODUCT-ROADMAP.md` both present), append `phase1:complete` to
`.gembaflow-meta/.bootstrap-status` (creating `.gembaflow-meta/` if needed).

On per-phase failure, STOP with a single summary message:
- Failing phase: 1 (Product Definition)
- Error: `<the failure surface from /bootstrap-product>`
- Recommended fix: `<actionable next step>`
Do not silently continue to the optional mockup gate or phase 2.

### Step 2b — Optional Visual Mockup & Reaction Gate

Between Product Definition (Phase 1) and Technical Architecture (Phase 2),
guide the operator through the optional `/mockup` reaction gate **before**
locking in technical architecture. Never jump straight from Phase 1 into
`/bootstrap-architecture`.

1. **Idempotency / skip-check (unless `--force`):**
   - If `grep -q "^mockup:complete$" .gembaflow-meta/.bootstrap-status` exits 0
     AND `docs/mockups/mockup.meta.yaml` exists: print
     `→ Mockup gate already complete; skipping /mockup.` and proceed to Step 3.
   - If `grep -q "^mockup:skipped$" .gembaflow-meta/.bootstrap-status` exits 0:
     print `→ Mockup gate previously skipped; continuing to /bootstrap-architecture.`
     and proceed to Step 3.

2. **Present the explicit choice before Phase 2:**
   Ask the operator using `ask_question` (or a numbered prompt where
   `ask_question` is unavailable):

   - Question: *"Before defining technical architecture, would you like to generate and react to a throwaway visual mockup from your PRD (`/mockup`)?"*
   - Options when `workshop.enabled` is not `true`:
     1. `(Recommended) Generate mockup and react to it first`
     2. `Skip mockup and go straight to technical architecture`
   - Options when `workshop.enabled` is `true`: put `(Recommended) Skip mockup and go straight to technical architecture` first, with `Generate mockup and react to it first` as the second option (workshops compress iteration zero, while still letting attendees opt in).

3. **If the operator chooses to generate a mockup:**
   - Invoke `/mockup` to generate `docs/mockups/index.html`,
     `docs/mockups/mockup.meta.yaml`, and `docs/mockups/README.md`.
   - On failure, STOP with the Step 2 failure summary (`Failing phase: Mockup Gate`),
     or offer to skip explicitly — never advance silently.
   - **Mandatory reaction pause:** Print `open docs/mockups/index.html` and a
     concise recap of the design signals written to `docs/mockups/mockup.meta.yaml`,
     then **STOP and wait for the operator's reaction**. Ask what feels right,
     what is missing, or what should change before architecture begins. If they
     want adjustments, iterate via `/mockup --regenerate` (applying their
     feedback) until they explicitly approve moving on to `/bootstrap-architecture`.
   - Once the operator confirms moving on, append `mockup:complete` to
     `.gembaflow-meta/.bootstrap-status` (creating `.gembaflow-meta/` if needed)
     and pass `docs/mockups/mockup.meta.yaml` plus their reaction notes as input
     to Step 3.

4. **If the operator chooses to skip:**
   - Append `mockup:skipped` to `.gembaflow-meta/.bootstrap-status` (creating
     `.gembaflow-meta/` if needed).
   - Print `→ Mockup gate skipped by operator; continuing to /bootstrap-architecture.`
   - Proceed to Step 3.

### Step 3 — Phase 2 (Technical Architecture)

Same pattern as Step 2:

- Skip-check: `phase2:complete` marker AND `docs/TECHNICAL-ARCHITECTURE.md` present
- On miss, invoke `/bootstrap-architecture`. On success, mark `phase2:complete`.
- On failure, STOP with the summary shape above (failing phase 2).

### Step 4 — Phase 3 (Agent Specialization)

- Skip-check: `phase3:complete` marker present (the per-phase command does its
  own internal idempotency; no artifact-existence fallback needed)
- On miss, invoke `/bootstrap-agents`. On success, mark `phase3:complete`.
- On failure, STOP with the summary shape above (failing phase 3).

### Step 5 — Phase 4 (Workflow Activation)

Check both signals:

- Status: `phase4:complete` marker
- Artifact: initialized beads tracker present (`.beads/metadata.json` exists).

If both present, skip with `→ Phase 4 already complete; skipping /bootstrap-workflow.`

Otherwise, invoke `/bootstrap-workflow`. On success, mark `phase4:complete`.
On failure, STOP with the summary shape above (failing phase 4).

### Step 5b — Completion marker

After `phase4:complete` is marked (whether phase 4 ran just now or the
skip-check passed but `.gembaflow-bootstrap-complete` is missing at the repo
root), run:

```bash
bash scripts/lib/bootstrap-marker.sh
```

This writes `.gembaflow-bootstrap-complete` (versioned JSON, `schema_version`
"1": `completed_at`, `version`, `mode`, optional `workshop` cohort,
`duration_seconds`), commits it as its own commit
(`chore(bootstrap): mark complete`), and pushes it so workshop instructors
can observe fleet bootstrap state via `scripts/workshop-fleet-check.sh`
(raw.githubusercontent.com fetch).

Push semantics: the default-branch push is EXPECTED to be rejected once the
Phase-4 ruleset exists (it blocks direct pushes to `main` for all actors —
rulesets have no admin exemption), so the script then pushes the marker
commit to the well-known fallback branch `gembaflow/bootstrap-marker`, which
the ruleset does not cover. The fleet-check reads that branch automatically
and reports GREEN with a "marker on fallback branch" annotation — either
push outcome is a success; relay the script's message as-is. Only if BOTH
pushes fail (network/auth) does the fork stay YELLOW; relay the script's
re-run guidance. Never fatal — continue to Step 6 in every case.

### Step 6 — Closing summary

Print a single closing block:

```
✓ Bootstrap complete.

  Mode: <solo|multi-bot>[, workshop (<cohort>)]
  Mockup: <docs/mockups/index.html | skipped>
  Marker: .gembaflow-bootstrap-complete <pushed to main|pushed to fallback branch gembaflow/bootstrap-marker|committed — push pending>
  Tracker: beads (bd), prefix <prefix from bd config / init-beads>
  Ready (top 3 from bd ready --json --limit 0):
    1. <bead-id> — <title>
    2. <bead-id> — <title>
    3. <bead-id> — <title>

  Next step: type /work-ticket to pick up the top ready bead.
```

If `bd ready` surfaces fewer than 3 beads, list however many exist (or
"*Nothing is ready — run /groom-backlog to complete DoR and unblock work.*").

## Critical Rules

1. **Never bypass `.gembaflow-meta/.bootstrap-status` (creating `.gembaflow-meta/` if needed).** It is the load-bearing
   interop signal between this skill and `bootstrap.sh`. Both entrypoints
   read and write the same file; bypassing means desync.
2. **Never silently continue past a per-phase failure.** STOP with the
   summary message so the operator knows exactly what failed and how to
   recover.
3. **Never invoke a per-phase command if its skip-check already passed.**
   `/bootstrap-product` and friends are operator-callable directly; running
   them redundantly inside `/bootstrap` would re-prompt the operator for
   answers they already gave.
4. **Always redact tokens in `gh auth status` output.** The redactor is
   one `sed` line; the cost of forgetting it is a workshop-demo token leak.
5. **Never jump directly from Phase 1 to Phase 2 without the mockup gate.**
   Always present the optional `/mockup` choice (unless `mockup:complete` or
   `mockup:skipped` is already recorded without `--force`), and if generated,
   wait for the operator's reaction before starting `/bootstrap-architecture`.

## Output format

Progress lines while running:

```
→ Preflight ok (mode: solo, account: jdoe)
→ Phase 1 already complete; skipping /bootstrap-product
→ Mockup gate generated docs/mockups/index.html; operator approved
→ Phase 2 running /bootstrap-architecture …
→ Phase 2 complete; marked
→ Phase 3 running /bootstrap-agents …
→ Phase 3 complete; marked
→ Phase 4 running /bootstrap-workflow …
→ Phase 4 complete; marked
```

End with the closing summary from Step 6.

## Invocation shape

```text
/bootstrap          # default — skip phases already marked complete
/bootstrap --force  # ignore status markers, re-run every phase (operator
                    #   confirms overwrite on each per-phase artifact)
```

## Related commands

- [`/bootstrap-product`](../bootstrap-product/SKILL.md) — phase 1, invoked from step 2
- [`/mockup`](../mockup/SKILL.md) — optional visual mockup & reaction gate, step 2b
- [`/bootstrap-architecture`](../bootstrap-architecture/SKILL.md) — phase 2, step 3
- [`/bootstrap-agents`](../bootstrap-agents/SKILL.md) — phase 3, step 4
- [`/bootstrap-workflow`](../bootstrap-workflow/SKILL.md) — phase 4, step 5
- [`/groom-backlog`](../groom-backlog/SKILL.md) — populate Ready after `/bootstrap`
- [`/work-ticket`](../work-ticket/SKILL.md) — pick up the top Ready ticket after grooming
