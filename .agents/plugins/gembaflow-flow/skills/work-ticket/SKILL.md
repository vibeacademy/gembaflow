---
name: work-ticket
description: "Pick up and work on the next ready ticket (bd ready)"
---

Launch the github-ticket-worker agent to implement the next prioritized ticket.

> **Reference**: See `docs/TICKET-FORMAT.md` for the expected ticket format, and
> AGENTS.md § "Work-Item Tracking (Beads)" for the canonical board-model mapping.

## Pre-Flight Verification (REQUIRED)

Before starting work on any ticket, verify the following. STOP and report to
the user if any check fails — do not continue with partial tooling.

1. **`gh` CLI is authenticated and the repository is accessible** — Run
   `gh auth status` and `gh repo view --json nameWithOwner`. If either fails,
   STOP and instruct the user to fix the issue.
2. **GitHub account is correct** — Run `gh auth status` and confirm the active
   account matches the expected worker/bot account. If only a personal account
   is active, STOP and instruct the user to run `scripts/ensure-github-account.sh`.
3. **Antigravity hooks are registered** — Check that hook files referenced in
   `.agents/plugins/gembaflow-flow/hooks.json` exist and are executable. WARN if any hook is
   missing or not executable.
4. **Beads tracker is available** — Run `bd ready --json --limit 0` and confirm it
   returns without error, and confirm `.beads/` exists. If either fails,
   STOP and report.

## Drain Mode Pre-Flight (REQUIRED when `DRAIN_CONTEXT` is set)

If `DRAIN_CONTEXT=true` is set in the environment (the signal that
`/work-ticket` was invoked from `/drain` — the drain orchestrator),
additionally verify:

1. **Safety class is present** — Run `bd show <id> --json` and confirm
   the bead's labels contain exactly **one** `safety:*` label. If zero or
   more than one, STOP with `safety:unclassified — abort`, leave the bead
   in place, and signal the drain orchestrator to continue with the
   next ticket (greedy failure semantics — a missing classification is
   the operator's call to make, not the worker's).
2. **Safety class is drain-eligible** — The single label must be one of
   `safety:flagged`, `safety:internal`, or `safety:reversible`. If the
   label is `safety:hot`, STOP with `safety:hot — refused by drain`,
   leave the bead unclaimed, and signal continue. Hot tickets are a
   feature, not a failure; they wait for the operator.

Standalone `/work-ticket` (when `DRAIN_CONTEXT` is unset, e.g. a human
runs the skill directly) does NOT require a safety label — this preserves
backward compatibility for human-driven work. The two drain-mode checks
above are gated on the env var exactly so this guarantee holds.

See [`docs/safety-classes.md`](../../docs/safety-classes.md) for the
taxonomy decision tree and worked examples.

**Pre-substitution placeholder check.** If you see any of the four
bootstrap-time templated values (documented in
[`docs/PLATFORM-GUIDE.md`](../../docs/PLATFORM-GUIDE.md) §
"Bootstrap-time templated values") still in their raw `{{ ... }}` form
anywhere in this file or other `.agents/plugins/gembaflow-flow/skills/*.md` files when you
read them, STOP with a message pointing the operator at
`bootstrap-workflow.md` — the substitution step hasn't run yet. Re-run
`bash scripts/substitute-config-placeholders.sh` (or re-bootstrap)
before proceeding. This avoids the failure mode where unsubstituted
template strings leak into runtime instructions.

## Critical Rules

1. **Branch from main**: `feature/<bead-id>-short-description` (e.g. `feature/va-3f2-checkout-webhook`)
2. **Claim the bead** before starting work: `bd update <id> --claim` (atomic — two workers can never grab the same bead)
3. **All tests must pass before pushing** — never use `--no-verify`
4. **Monitor CI after PR creation**: `gh pr checks <PR_NUMBER> --watch` — fix failures up to 3 times
5. **Mark the bead in review** once the PR opens: `bd update <id> --add-label in-review --add-label pr:<N>` plus `bd comment <id> "PR: <url>"`
6. **Auto-handoff to `pr-reviewer` on green CI** — once CI is green and the bead carries the `in-review` label, launch the `pr-reviewer` agent via `invoke_subagent` immediately. Do not pause for human approval; green CI means the human is out of the loop until the GO/NO-GO is posted. (Solo mode only — swarm mode skips this; the orchestrator handles review timing.)
7. **Never merge PRs** — human reviewer does this
8. **Never commit directly to main** — always use feature branches and PRs
9. **Never `bd close`** — workers never close beads (critical rule 10); only the orchestrator/human path closes, after the merge is confirmed
10. **Stale descriptions**: if the bead text contradicts repo reality, state your interpretation in the PR body and flag it for the reviewer — never silently reinterpret or blindly obey
11. **Workshop mode (conditional)**: if `.gembaflow-config.json` has `workshop.enabled: true`, the `github-ticket-worker` agent's "Workshop Mode" section applies — pattern-first (cite the `docs/PATTERN-LIBRARY.md` pattern number in the PR body), Next.js + Supabase stack locked (no mobile), and the facilitator infra fence (`render.yaml` service name, secrets, `.github/workflows/*` are off-limits). Absent block or `enabled: false` → this rule is inert.

## Workflow Steps

1. **Select Ticket** — Run `bd ready --json --limit 0` and filter to tasks
   (`bd ready --json --limit 0 --type=task`, or `bd ready --json --limit 0 | jq 'map(select(.issue_type == "task"))'`,
   sanitized per bd JSON hygiene — `docs/BEADS-CONVENTIONS.md` § "Script conventions" item 3),
   then take the highest-priority bead. Verify Definition of Ready
   (`bd ready` is mechanical open+unblocked — it does not check DoR
   completeness) and confirm no blockers
2. **Validate Ticket Format** — Check the ticket body for the 4 Power Sections:
   - **A. Environment Context**, **B. Guardrails**, **C. Happy Path**, **D. Definition of Done**
   - If any section is missing or empty:
     1. **STOP** and report to the user exactly which sections are missing —
        make the upstream formatting failure visible as a process problem
     2. Read `docs/TICKET-FORMAT.md`, `docs/TECHNICAL-ARCHITECTURE.md`,
        `docs/AGENTIC-CONTROLS.md`, and the parent epic
     3. Draft the missing sections following `docs/TICKET-FORMAT.md` exactly
     4. Present the draft to the user with a clear diff showing what was added —
        **do not proceed until the user explicitly approves**
     5. Append the user-approved sections with `bd note <id>` — scope
        amendments go in notes, never description rewrites
   - If all 4 sections are present → proceed normally (no delay)
3. **Load Context from Past Sessions** — Gather sibling history from Beads
   and optional cross-session context from Memory MCP (silently skip Memory
   MCP if not configured or returns no results):
   - If the ticket has a parent epic, check recent sibling completions via
     `bd list --parent <epic> --status=closed --json --limit 0` (the
     authoritative record — no `CompletedTicket-*` entities).
   - Extract domain keywords from the ticket title and labels.
   - `search_nodes` for `Suggestion-` (`status: open`) matching those keywords
     as optional "while you're in this file" context (cap: 3 results).
   - `search_nodes` for `Pattern-` matching those keywords (cap: 3 results).
   - `search_nodes` for `Lesson-` matching those keywords (cap: 3 results).
   - Summarize findings in a brief "Context from past sessions" note before
     proceeding. If no relevant entities found, proceed silently.
4. **Setup** — Claim the bead (`bd update <id> --claim`), then create the
   branch: `feature/<bead-id>-short-description`
5. **Implement** — Follow AGENTS.md standards, write clean code, follow existing patterns
6. **Test Locally** — Run lint and tests. Do NOT push if any fail.
7. **Push** — If pre-push hook fails, fix and retry (see Reference below)
8. **Create PR** — Detailed description; the PR body cites `Bead: <id>`
   (`Closes #N` is retired); copy the bead's `safety:*` label onto the PR.
   Once the PR opens: `bd update <id> --add-label in-review --add-label pr:<N>`
   and `bd comment <id> "PR: <url>"`
9. **Monitor CI** — Watch checks, auto-fix failures (max 3 attempts)
10. **Hand off to reviewer** — On green CI, launch the `pr-reviewer` agent via `invoke_subagent` with the PR number. Wait for the GO/NO-GO verdict to be posted before returning. If CI never reaches green within 3 fix attempts, do NOT hand off — leave the escalation comment per the protocol below and stop.

## Quick Fix Protocol

For small bug fixes, content updates, or changes that don't warrant full ticket
ceremony, use this lightweight workflow instead of the standard ticket flow.

**When to use Quick Fix Protocol:**
- Bug fixes found during development (not from a ticket)
- Content or copy updates (data files, presets, text changes)
- Config tweaks (linter rules, CI fixes, dependency bumps)
- Any change the user explicitly requests without a ticket

**Quick Fix Workflow:**
1. Create a branch: `fix/short-description` or `content/short-description`
2. Implement the change
3. Test locally — all tests must pass
4. Push and create PR with "Quick fix — no linked bead" in the description
5. **Do NOT touch any beads** — there is no linked bead to claim or label
6. **Do NOT guess which bead this corresponds to** — if unsure, ask the user

**What Quick Fix does NOT skip:**
- Branch requirement (never commit to main)
- PR requirement (never merge without review)
- Test requirement (never push with failing tests)
- Account verification (still use worker bot account)

## Usage

```
/work-ticket
/work-ticket va-3f2
```

---

## Reference Material

### Pre-Push Hook Failure Protocol

```bash
# 1. Read the error output
# 2. Fix the issue (often auto-fixable):
uv run ruff check . --fix
# 3. Stage and amend:
git add -A && git commit --amend --no-edit
# 4. Push again:
git push origin <branch> --force-with-lease
```

| Error | Fix |
|-------|-----|
| `W293 Blank line contains whitespace` | `uv run ruff check --fix` |
| `F401 imported but unused` | Remove the unused import |
| `I001 Import block is un-sorted` | `uv run ruff check --fix` |
| `pytest` failures | Fix the failing test or the code it tests |

### CI Monitoring Protocol

```bash
gh pr checks <PR_NUMBER> --watch
# If checks fail:
gh run list --branch <BRANCH> --status failure --limit 1 --json databaseId,name
gh run view <RUN_ID> --log-failed
# Fix, commit, push, repeat (max 3 attempts)
```

| Failure Type | Response |
|--------------|----------|
| Lint errors (ruff) | Fix the specific lint violations |
| Test failures | Fix the failing test or the code it tests |
| Import errors | Fix import paths or add missing dependencies |
| Build failures | Fix build configuration or dependencies |

### When to Stop Retrying

Stop after 3 fix attempts OR when encountering:

- Flaky tests that pass/fail randomly (note in PR comment)
- Infrastructure issues (GitHub Actions outage)
- Failures requiring architectural changes beyond ticket scope
- Missing secrets or environment configuration

**Escalation**: Leave a detailed PR comment explaining what was tried,
what's failing, and recommended next steps.

### Workflow Rules

- Only work on beads surfaced by `bd ready` (filtered to `--type=task`)
- One ticket at a time (no parallel work)
- Agent is responsible for delivering a clean, CI-passing PR

### Output Format

Report each step with a Progress Line, then end your output with a Result Block:

```
→ Claimed va-21 (bd update --claim)
→ Created branch: feature/va-21-health-check
→ Implemented health check endpoint
→ Tests passing (3/3)
→ Pushed to origin
→ Created PR #108 (Bead: va-21, safety label copied)
→ Labeled va-21 in-review + pr:108, commented PR URL
→ CI green (1 fix attempt: ruff)
→ Handed off to pr-reviewer (GO posted)

---

**Result:** PR created and reviewed
PR: #108 — feat: add health check endpoint
Branch: feature/va-21-health-check
Bead: va-21 — labeled in-review + pr:108
CI: green
Review: GO posted by pr-reviewer
```

If CI does not reach green within 3 fix attempts, the handoff is skipped and the Result Block reflects the escalation instead:

```
→ Created PR #108 (Bead: va-21, safety label copied)
→ Labeled va-21 in-review + pr:108, commented PR URL
→ CI failed (3 fix attempts exhausted)
→ Posted escalation comment on PR
→ Bead va-21 left claimed — awaiting human

---

**Result:** PR created — escalated, no handoff
PR: #108 — feat: add health check endpoint
Bead: va-21 — claimed, awaiting human
CI: red after 3 attempts (test failure: <summary>)
Review: not started — awaiting human
```
