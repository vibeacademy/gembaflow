# Epic-Branch Workflow

Gemba Flow's epic-branch delivery workflow for work organized as a beads epic:
**one epic = one branch, one reviewed commit per bead, preview deploys only
at meaningful checkpoints, and one PR-level review at the end.**

This document is the single canonical description of the flow (Critical Rule
7). Agent and command files reference sections here instead of restating them.

## Why

The trunk flow (`/work-ticket`) opens a PR per bead, and every PR push can
trigger CI, a Render preview build, and a Supabase branch. For multi-bead
epics, most of those cycles validate nothing a local lint/typecheck/test run did
not already prove. This flow spends remote CI and Render compute only when
there is something a deployed environment or full epic PR can tell us that a
laptop cannot.

## Shape at a glance

```text
/explain-bead [id]        (optional, read-only: ELI5 + why-now + where it lands)
        |
/deliver <id>             (per bead, local only, no CI)
   bead-worker -> bead-reviewer -> review-adjudicator -> [human escalations]
        -> bead-worker remediation (max 2 rounds) -> commit -> push branch
        |
   (repeat per bead; optional checkpoint when a bead is labeled checkpoint:preview)
        |
/validate-epic <epic-id> [--checkpoint]
   PR (draft for checkpoints) -> [render preview] title tag (opt-in)
        -> local gate + preview checks -> bdd:pass | bdd:fail
        -> (full mode, on pass) epic-reviewer posts GO / NO-GO
        |
Human merges (rebase-merge or merge commit; never squash)
        |
Orchestrator closes every child bead + the epic with provenance
```

## Branch model

| Concept | Rule |
|---|---|
| Branch name | `epic/<epic-id>-short-description` (e.g. `epic/gf-7le-epic-branch-workflow`) |
| Branch lifetime | The life of the epic. Size epics to roughly 8 beads or a few days of work. |
| Commits | One conventional commit per `/deliver` run, made after adjudication. Footer carries `Bead: <id>`. A bead normally has one commit; rework after a failed `/validate-epic` adds another with the same trailer, never rewriting the first. |
| Pushing | `/deliver` pushes the branch after each bead (`git push --no-verify` is still forbidden; the local pre-push hook still runs). |
| Syncing with `main` | Rebase onto `origin/main` before every `/validate-epic` run. `git push --force-with-lease` is allowed on `epic/*` branches only. |
| Merge strategy | Rebase-merge or merge commit. **Never squash** — the per-bead commit history is the review map. |

`.gitattributes` marks `.beads/*.jsonl` as `-diff linguist-generated`, so
`git diff`, `git show`, and `git log -p` print "Binary files differ" for the
bd exports instead of walls of JSON (add `--text` to see them); agents read
bead data via `bd show <id> --json`, never from the export (see
`docs/BEADS-CONVENTIONS.md`, Mechanical hygiene).

Out-of-epic work (hotfixes, quick fixes, framework upgrades) still uses trunk
flow; a standalone bead can use trunk flow either through `/work-ticket` or
through `/deliver` in trunk mode (see "Trunk mode" below).

## Bead lifecycle

| State | bd representation | Set by |
|---|---|---|
| Ready | open, unblocked, child of the epic (`--parent <epic-id>`) | grooming |
| In progress | `bd update <id> --claim` | `/deliver` pre-flight |
| Committed | still claimed + labels `committed`, `commit:<short-sha>` | `/deliver` after commit |
| Needs rework | status back to `open`, `committed` removed, `rework` added, `bd note` with the cause | `/validate-epic` on validation failure |
| Done | `bd close <id> --reason="PR #N merged to main (epic <epic-id>) after GO review"` | orchestrator/human, only after `gh pr view <N> --json state,mergedAt` confirms the merge |

Beads stay open until the PR merges (Critical Rule 10). A committed bead is
claimed, so it never reappears in `bd ready`.

The flip side: `bd ready` also treats a committed bead as an unfinished
blocker, so inside an epic it hides beads that are actually deliverable. Use
`./scripts/epic-ready.sh <epic-id>` instead: it counts a blocker as satisfied
when it is closed or labeled `committed`. `/deliver` uses the same script for
its blocker check.

### Labels added by this workflow

| Label | Meaning |
|---|---|
| `committed` | Bead's reviewed commit is on the epic branch |
| `commit:<short-sha>` | Which commit; updated if the commit is rewritten by a rebase |
| `checkpoint:preview` | Set at grooming: after this bead commits, a preview checkpoint is worth running |
| `rework` | Validation on the preview implicated this bead; `/deliver` it again |
| `bdd:pass` / `bdd:fail` | On the epic bead (and the PR): result of the latest `/validate-epic` run |
| `verdict:go` / `verdict:no-go` | On the epic bead: `epic-reviewer`'s verdict |
| `followup:<epic-id>` | A DEFER bead from this epic's reviews; lives in the backlog, not under the epic |

All other labels keep their meaning from `docs/BEADS-CONVENTIONS.md`. Every
child bead still carries exactly one `safety:*` label; the epic PR carries the
most restrictive class among its children (`hot` > `reversible` > `flagged` >
`internal`).

## Agents

Four agents serve this flow alongside the trunk-flow agents:

| Agent | Grain | Does | Cannot do |
|---|---|---|---|
| `bead-worker` | One bead | Implements, writes/updates tests, runs local checks, reports | Commit, push, open PRs, close beads |
| `bead-reviewer` | One bead's uncommitted diff | Reviews the working tree against the bead's acceptance criteria | Edit files, run mutating commands |
| `review-adjudicator` | Each review finding | Rules ACTION / DEFER / REJECT / ESCALATE | Edit files, overrule a human decision |
| `epic-reviewer` | The whole epic PR | Zoomed-out review across beads; posts GO (`APPROVE`) / NO-GO (comment) | Merge, edit files |

Subagents cannot launch subagents, so the worker does not "hand off" to the
reviewer directly: `/deliver` runs in the main session and calls each agent in
turn. Human escalations are also asked in the main session, because only the
main session can ask the operator questions.

### Adjudication rulings

| Ruling | Meaning | Consequence |
|---|---|---|
| ACTION | Real defect or acceptance-criteria gap in this bead's scope | Worker fixes it in the remediation round |
| DEFER | Valid but out of this bead's scope | New backlog bead, **not** a child of the epic (so it can't hold the epic open), linked with `--type discovered-from` and labeled `followup:<epic-id>` |
| REJECT | Wrong, already handled, or pure taste | Dropped; the reason is recorded in the bead note |
| ESCALATE | A genuine trade-off only the operator can decide (product behavior, irreversible data change, security posture, scope) | Shown to the operator with options, risks, puts and takes, and a recommendation |

Escalations are for real judgment calls, not routine taste. The adjudicator
must name what each option costs. Remediation is capped at **2 rounds**; if
findings still rule ACTION after round 2, the bead escalates to the operator.

## Preview environments

Previews on Render are **opt-in**, controlled explicitly via the PR title:

- **`render.yaml`** sets `previews.generation: manual`. Render only spins up a
  preview service when the PR title contains `[render preview]`.
- **`.github/workflows/preview-deploy.yml`** checks
  `contains(github.event.pull_request.title, '[render preview]')` before
  running `Deploy to Render Preview`, so PRs without the tag skip the polling
  job cleanly instead of timing out waiting on a preview service that will
  never exist.

**Title guard (canonical rule).** A PR title must contain `[render preview]`
only when the operator asked for a preview or the change is user-facing and a
reviewer needs to see it live; never inherit it by accident from commit messages:

- Commit subjects never contain the literal tag. Write "render-preview tag" or
  "opt-in Render previews" instead.
- Before opening or retitling a PR, verify the title does not carry the literal
  tag unless the opt-in condition holds (`/validate-epic` adds it deliberately
  when running against a deployed preview).

## Local CI gate

`npm run validate` (`scripts/validate-ci-local.sh`) runs the fast, local
CI validators before every commit and preview cycle: markdownlint (when
`markdownlint-cli2` is installed), `validate-json.sh`,
`validate-version-parity.sh`, `validate-scripts.sh`, `validate-commands.sh`,
`validate-agents.sh`, `check-template-cleanliness.sh`,
`validate-agent-policies.sh`, `lint-agent-policies.sh`,
`test-ensure-github-account.sh`, `verify-agent-restrictions.sh` (`protocol` and
`docs`), and `node ./scripts/render-boards.mjs --check`. It runs every check
even after a failure and exits 1 if any failed. It requires `shellcheck`
installed (matching CI).

`/deliver` final checks and `/validate-epic`'s local gate both run
`npm run lint && npm run typecheck && npm test && npm run validate`, so CI
failures surface before pushing. When a step is added to or removed from
`.github/workflows/ci.yml`, update `scripts/validate-ci-local.sh` in the same
change.

## Commands

| Command | Purpose |
|---|---|
| `/explain-bead [id] [--note]` | Read-only ELI5: what the bead is, what it delivers, why now, where it lands |
| `/deliver <id>` | Worker, review, adjudicate, remediate, commit, push branch. No parent epic: trunk mode, which also opens the PR |
| `/validate-epic <epic-id> [--checkpoint]` | Local gate + PR + optional preview + end-to-end verification; in full mode, `epic-reviewer` on pass |

### Checkpoints

A bead labeled `checkpoint:preview` at grooming marks a point where a deployed
environment can verify something new (first end-to-end path works, a schema
migration lands, an auth flow changes). After such a bead commits, `/deliver`
suggests `/validate-epic <epic-id> --checkpoint`. A checkpoint run opens or
reuses the epic PR as a **draft**, runs validation without launching
`epic-reviewer`, and strips the preview trigger afterward if unneeded.

## Trunk mode

`/deliver <id>` on a bead with **no parent** runs in trunk mode instead of
stopping. (A bead that is itself an epic still stops; a bead whose parent is
not an epic stops too.)

The review loop is the same `bead-worker` → `bead-reviewer` →
`review-adjudicator` loop (max 3 reviews), run with `epic: none`. Differences:

| Step | Epic mode | Trunk mode |
|---|---|---|
| Branch | `epic/<epic>-*` | `feature/<id>-<slug>` from `origin/main`, never `main` |
| Blocker check | `scripts/epic-ready.sh` | `bd ready` |
| `DEFER` follow-ups | Memory MCP `Suggestion-*` (or `bd` label `followup:<epic>` for exceptions/`"beads"`) | Memory MCP `Suggestion-*` (or `bd` label `followup:<id>` for exceptions/`"beads"`) |
| After the commit | `committed` + `commit:<sha>` labels, push, stop | push, open PR, `in-review` + `pr:<N>` labels, `bd comment` PR URL, watch CI |
| Handoff | `/validate-epic`, then `epic-reviewer` | `pr-reviewer` on green CI |
| Closing | After the epic PR merges | After the PR merges, by the orchestrator/human |

Unchanged in both modes: clean-tree allowance for bd's auto-exports
(`.beads/issues.jsonl`, `.beads/interactions.jsonl`) and ride-along reports
(`reports/retros/`, `reports/iterations/`, and legacy `reports/session-journals/`),
explicit staging (never `git add -A`), local gates, no `--no-verify`, and no
`bd close` by workers.

## Reports ride along

`/retro` writes `reports/retros/*.md` and `/plan-iteration` writes
`reports/iterations/*.md` (legacy repos may also have `reports/session-journals/*.md`),
which can sit untracked between branches. They would trip the clean-tree check
of delivery commands and do not merit a separate branch and PR, so they ride
along on the next working branch going to `main`:

- **Who:** `/deliver` (epic and trunk mode), `/validate-epic`, `/work-ticket`,
  and `github-ticket-worker` branch setup.
- **When:** Right after creating or switching to the working branch, before the
  clean-tree check completes and before recording `BASE` (never on `main`).
- **What qualifies:** Untracked or modified files under `reports/retros/`,
  `reports/iterations/`, or legacy `reports/session-journals/`.
- **How:** Stage only those paths (never `git add -A`; never edit or delete
  report content) and commit them separately as
  `docs(reports): <short description>` (legacy journals may use `docs(journal)`).
  Because this precedes `BASE`, `bead-reviewer` and `review-adjudicator` do not
  review it as part of the bead diff.

## Definition of Done (epic flow)

A child bead is done when: its acceptance criteria are met, its commit
survived adjudication, `/validate-epic` passed, `epic-reviewer` posted GO, a
human merged the epic PR, and the bead is closed with provenance. The epic
closes last, with the same provenance.

## Deviations from the framework baseline

| Framework rule | Epic-branch flow |
|---|---|
| `feature/<bead-id>-...` branches | `epic/<epic-id>-...` branches, life of the epic |
| PR body cites `Bead: <id>` | PR body cites `Epic: <id>` plus one `Bead: <id>` line per child |
| Definition of Done: per-bead PR merged | Epic PR merged; all children close together |
| `pr-reviewer` per bead PR | `bead-reviewer` per bead (local) + `epic-reviewer` per epic PR |
