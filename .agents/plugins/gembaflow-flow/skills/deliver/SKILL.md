---
name: deliver
description: "Deliver one bead \u2014 bead-worker \u2192 bead-reviewer \u2192 review-adjudicator \u2192 commit on its epic branch (epic mode), or on a feature branch with a PR (trunk mode, no parent epic)"
---

Deliver one bead: implement it, review the local diff, adjudicate the review,
ask the operator only what is theirs to decide, remediate, and commit one
reviewed commit. Two modes, chosen from the bead's parent:

| Mode | When | Branch | Ends with |
|---|---|---|---|
| Epic | Bead has a parent epic | `epic/<epic>-*` | One reviewed commit, pushed. No PR, no CI. |
| Trunk | Bead has no parent | `feature/<id>-<slug>` from `origin/main` | One reviewed commit, pushed, PR opened, CI watched, `pr-reviewer` verdict. |

The review loop is identical in both modes; only the branch, the commit
wrap-up and the handoff differ. Epic mode is the default and is unchanged by
trunk mode. When to prefer trunk mode over `/work-ticket`:
`docs/EPIC-BRANCH-WORKFLOW.md` § "Trunk mode".

Spec: `docs/EPIC-BRANCH-WORKFLOW.md`. Read it first if you have not this
session.

Arguments: the arguments passed to `/deliver`

## How this command runs

**You (the main session) are the orchestrator.** Subagents cannot launch
subagents, so you launch each agent in turn with invoke_subagent
(`TypeName`: `bead-worker`, `bead-reviewer`, `review-adjudicator`) and
pass results between them. You are also the only one who may ask the operator
questions (ask_question), commit, push, and change bd state.

Report progress with `→` / `✗` lines (AGENTS.md "Agent Output Format").

In trunk mode pass `epic: none` to `bead-worker`, `bead-reviewer` and
`review-adjudicator`; they skip the epic lookups.

## Critical rules

1. Never commit to `main`. Never `--no-verify`. Never squash or rewrite earlier bead commits.
2. Never `bd close`. Epic mode: beads close only after the epic PR merges. Trunk mode: only the orchestrator/human closes, after `gh pr view <N> --json state,mergedAt` confirms the merge.
3. One bead per run, one commit per run. A reworked bead gets an additional commit; never amend or rewrite an earlier one.
4. Operator decisions are binding for the rest of the run, and are recorded with `bd note`.
5. Every bd parse uses `--json` and follows `docs/BEADS-CONVENTIONS.md` § "Script conventions".
6. When creating beads, always pass `--no-inherit-labels` (children otherwise inherit the epic's `effort:*` label).

## 1. Pre-flight (fail closed)

1. **Bead and mode.** `bd show <id> --json`. Stop if it does not exist, is
   closed, or is itself an epic. Then pick the mode:
   - **Has a parent:** the parent must have `issue_type` `epic`, else stop.
     Epic mode; call the parent `<epic>`.
   - **No parent:** trunk mode; `<epic>` is `none` everywhere below. Say so:
     `→ <id> has no parent epic: trunk mode (feature branch + PR)`.
2. **Status.**
   - `open`: proceed.
   - `in_progress` with `committed` label (epic mode), or with `in-review`
     and `pr:<N>` labels (trunk mode) and no NO-GO verdict pending: stop —
     already delivered. Point to `/validate-epic`, the open PR, or the next
     bead.
   - `in_progress` without those labels: only with `--resume` (an earlier run
     stopped mid-way). In trunk mode, `--resume` on a bead whose PR got a
     NO-GO review also works: treat the review's required changes as ACTION
     items and start at step 2a in `remediate` mode with `round = 1`; the
     fix lands as a new commit on the same branch and PR. `--resume` skips the claim and the clean-tree check but
     still runs step 5's report ride-along commit (stage only `reports/retros/`,
     `reports/iterations/`, or legacy `reports/session-journals/` paths) before
     step 8 records `BASE`. Read the
     bead notes: if the latest `/deliver round <n> rulings` note has ACTION
     items, start at step 2a in `remediate` mode with those items, the
     operator decisions noted after it, and `round = <n> + 1`. With no
     rulings note, start at round 1 in `implement` mode (the worker sees and
     builds on the existing diff).
3. **Blockers.** Epic mode: `./scripts/epic-ready.sh <epic> --check <id>`.
   Exit 1 means blocked: show the blockers and stop. Do not use `bd ready`
   for this (committed beads stay open, so it under-reports inside an epic).
   Trunk mode: there are no committed siblings, so plain `bd ready` is
   right: `<id>` must appear in `bd ready --json --limit 0` (skip this check
   with `--resume`, where the bead is already claimed); otherwise show its
   open blockers (`bd dep list <id> --json`) and stop.
4. **Branch.** Trunk mode: never work on `main`.
   - On `feature/<id>-*`: stay.
   - Otherwise, if a local or remote `feature/<id>-*` branch exists, switch to
     it (remote-only: `git switch --track origin/<branch>`).
   - Otherwise `git fetch origin && git switch -c feature/<id>-<slug> origin/main`,
     with `<slug>` a 2-5 word kebab-case summary of the bead title. If the
     switch fails because of the bd auto-exports, stash both
     (`git stash push -- .beads/issues.jsonl .beads/interactions.jsonl`) per
     `docs/BEADS.md`.
   - Any other branch (an `epic/*` branch included): stop and say so.

   Epic mode: the current branch must be `epic/<epic>-*`.
   - On a different `epic/*` branch: stop and say so.
   - Otherwise, if a local or remote branch `epic/<epic>-*` exists, switch to
     it (`git switch <branch>`; for remote-only, `git switch --track origin/<branch>`).
   - Otherwise create it from fresh `main`:
     `git fetch origin && git switch -c epic/<epic>-<slug> origin/main`, with
     `<slug>` a 2-5 word kebab-case summary of the epic title.
5. **Reports ride along, then clean tree.** First commit any pending retro or
   iteration reports (`reports/retros/`, `reports/iterations/`, or legacy
   `reports/session-journals/` if present) on this branch as their own
   `docs(reports)` commit, per `docs/EPIC-BRANCH-WORKFLOW.md` § "Reports ride
   along" (not a bead commit; it precedes `BASE`). Then `git status --porcelain`
   may show only `.beads/issues.jsonl` and `.beads/interactions.jsonl` (bd's
   auto-exports; the committed `.beads/` files are listed in `docs/BEADS.md`).
   Anything else, including any other `.beads/` file: stop and show it.
6. **Main-drift pre-check (epic mode).** Before claiming in epic mode, run
   `git fetch origin --quiet` and check `git log HEAD..origin/main --oneline`:
   if `origin/main` has moved ahead and touched files relevant to `<id>`,
   surface those commits to the operator before building on a drifted base.
7. **Claim.** `bd update <id> --claim --json`. If it fails, someone else holds
   it: stop.
8. **Base.** Record `BASE=$(git rev-parse HEAD)`.

```
→ Pre-flight: <id> "<title>" on <branch>, claimed
```

## 2. Review loop (at most 3 review rounds = 2 remediation rounds)

For `round` = 1, 2, 3:

**a. Worker.** On round 1, before launching `bead-worker`, call Memory MCP
`search_nodes` for `Suggestion-` or the bead's touched domain/paths and include
any matching `status: open` `Project-<repo>` suggestions as optional,
non-blocking "while you're in this file" context (skip silently if Memory MCP
is unavailable). Launch `bead-worker` with: mode (`implement` on round 1,
`remediate` after), bead id, epic id, and in remediate mode the ACTION
instructions plus every operator decision so far, verbatim. If it reports
`Status: blocked`, show the reason and stop the run (the bead stays claimed
and uncommitted; `--resume` picks it up). Before launching `bead-reviewer`,
verify the worker's `Local checks` and tree: if the diff touches
`supabase/migrations/` or `adapters/*postgres*` and `postgres-integration` is
not `pass`, or if it adds/modifies `e2e/` scenarios and `bdd` is not `pass`
(or `test-results/` / `playwright-report/` remain in the tree), send it back
once (`send_message`) to run the missing check and clean up artifacts.

**b. Reviewer.** Launch `bead-reviewer` with bead, epic, round, the worker's
report, and on rounds > 1 the previous rulings. `bead-reviewer` stays
strictly read-only (no edits, no scratch/probe test files in the working tree)
and returns findings + `Commands run` to you rather than running `gh`/`bd`
writes inside a sandbox. If its result has no `Commands run` section, or a
`Local checks` value that the listed commands don't support, send it back
once (send_message) asking for the missing evidence before going to the
adjudicator. Pass the `Commands run` list on to the adjudicator.

**c. Adjudicator.** Launch `review-adjudicator` with bead, epic, round, the
reviewer's report, the worker's report, and earlier rulings and decisions.
`review-adjudicator` also stays read-only and returns rulings; only you (the
orchestrator) update `bd`, run `git`, or prompt the operator.

**d. Act on the rulings.**

- **Rulings note** (every round, before anything else, so `--resume` can
  pick up mid-loop):
  `bd note <id> "/deliver round <n> rulings: verdict <V>. ACTION: <F#: instruction; ...>. DEFER: <F#>. REJECT: <F#: reason>. ESCALATE: <E#>."`
- **DEFER**: route per `.agents/plugins/gembaflow-flow/skills/project-memory/references/sop-review-suggestions-to-memory.md`:
  - **Default (`reviewSuggestionsTarget: "memory"`, `polish` / `refactor`)**:
    do NOT run `bd create`. Search Memory MCP first (`search_nodes`), append to
    a matching open `Suggestion-<domain>-<short-name>` via `add_observations` or
    create a new `ReviewSuggestion` entity linked via
    `originated_in -> Project-<repo>`, and record the entity name(s) in the
    `bd note` line below.
  - **Exceptions (file a backlog bead via `bd create`)**: `hardening` /
    security / data-integrity findings, stuck-bead deferred `ACTION`s (step 2e),
    a `Suggestion-*` reaching **2+ occurrences** across separate beads/PRs
    (when promoted from memory, call `delete_observations` to remove
    `"status: open"` and `add_observations` to append `"status: promoted:<new-id>"`),
    `"reviewSuggestionsTarget": "beads"` in `.gembaflow-config.json`, or when
    Memory MCP is unavailable. Create backlog beads outside the epic (never a
    child, or it holds the epic open) and triage priority on the finding's own
    severity (`2` for P2 default or `3` for P3 polish; in trunk mode use
    `followup:<id>` in place of `followup:<epic>`):
    ```bash
    bd create "<title>" --type=task -p <2|3> --no-inherit-labels \
      -l "effort:<X>,<the bead's safety:* label>,followup:<epic>" \
      --deps "discovered-from:<id>" -d "<description>

    Deferred from /deliver review of <id>, round <n>." --json
    ```
- **REJECT**: no action now; recorded in the summary note (step 3).
- **ESCALATE**: ask the operator (see "Escalations" below), then record each
  answer: `bd note <id> "Operator decision (round <n>, <E#>): <question> -> <option>. Reason given: <notes or none>"`.

**e. Decide.**

| Adjudicator verdict | Next |
|---|---|
| COMMIT | Leave the loop |
| REMEDIATE, and round < 3 | Next round. If there are no ACTION items and no operator decision requires a code change, leave the loop instead. |
| ESCALATE-BEAD, or REMEDIATE on round 3 | Ask the operator the bead-level question below |

Bead-level question (ask_question, one question, header `Bead stuck`):

- **Commit as-is, defer the rest (Recommended only if remaining items are non-critical)**: remaining ACTION items become DEFER beads; commit.
- **One more round**: a fourth review round, then this question again.
- **Stop, keep it uncommitted**: leave the diff in the tree and the bead claimed; the operator takes over or uses `--resume` later.
- **Split the bead**: the operator describes the split; create the split-off beads as children of the epic (`--parent <epic>`, since the epic needs them; in trunk mode, as standalone beads with `discovered-from:<id>`), then commit what is done.

```
→ Round <n>: <A> action / <D> defer / <R> reject / <E> escalate — <verdict>
```

## Escalations

Before calling ask_question, print each escalation's **Context** paragraph
as text, so the operator reads it before choosing. Then ask, at most 4
questions per call:

- `question`: the adjudicator's Question
- `header`: up to 12 characters naming the topic
- `options`: the adjudicator's options, the recommended one first, with
  "(Recommended)" appended to its label. Each `description` is:
  `<what happens>. Puts: <...>. Takes: <...>. Risk: <Low|Medium|High> — <why>.`
- `multiSelect`: false

If the operator picks "Other", treat their text as the decision and pass it to
the worker verbatim.

## 3. Commit

1. **Final checks** (you run these, not the worker):
   `npm run lint && npm run typecheck && npm test && npm run validate`
   (the CI validators; see `docs/EPIC-BRANCH-WORKFLOW.md` § "Local CI gate"). Red: go back to the loop
   as an ACTION item if a round remains, otherwise ask the bead-level question.
2. **Stage precisely.** Stage the files listed in the worker's last
   "Files changed", the bd auto-exports (`.beads/issues.jsonl` and
   `.beads/interactions.jsonl`, whichever are modified), and nothing else.
   Then `git status --porcelain`: if anything unexpected is still modified
   or untracked, show it to the operator and ask whether to include it,
   leave it, or stop. Never `git add -A`.
3. **Summary note.**
   `bd note <id> "/deliver: <rounds> round(s). Actioned: <n>. Deferred: <new bead ids and/or Suggestion-* entities>. Rejected: <F#: reason; ...>. Escalated: <n> (decisions in notes)."`
4. **Commit** with a conventional message (`.agents/plugins/gembaflow-flow/skills/commit/SKILL.md`). Start
   from the worker's proposed subject and fix it if needed (no literal
   render-preview tag in the subject; see
   `docs/EPIC-BRANCH-WORKFLOW.md` "Preview environments", "Title guard" for why):
   ```
   <type>(<scope>): <subject>

   <2-4 lines: what changed and why>

   Review: <rounds> round(s); <A> actioned, <D> deferred, <R> rejected, <E> escalated
   Bead: <id>
   <attribution trailer for this session, if any>
   ```
5. **Label (epic mode only; trunk mode labels at step 3a).**
   ```bash
   SHA=$(git rev-parse --short HEAD)
   bd update <id> --add-label committed --add-label "commit:$SHA" --remove-label rework --json
   ```
   A reworked bead keeps its earlier `commit:*` label and gains this one.
   This changes `.beads/issues.jsonl` (and possibly
   `.beads/interactions.jsonl`) again; they ride along with the next
   commit. That lag is expected.
6. **Push the branch (epic mode; trunk mode: step 3a).** First look for a live preview:
   ```bash
   gh pr list --head <branch> --state open --json number,labels,title
   ```
   No open PR, or its title lacks `[render preview]`: `git push -u origin <branch>`
   (the pre-push hook runs; never bypass it). Nothing rebuilds.

   Open PR with `[render preview]`: this push reruns full CI and rebuilds the
   Render preview (`docs/EPIC-BRANCH-WORKFLOW.md` § "Preview environments").
   Print that cost (a full CI run + Render rebuild), then ask (ask_question,
   header `Preview on`, format per Escalations above). Question text: "This
   push will run full CI on the open epic PR and rebuild its Render preview;
   how should /deliver push?"
   - **Turn switches off, then push (Recommended)**: run the teardown
     commands from `/validate-epic` step 6 (drop `[render preview]` from the
     title), then push. Puts: no preview rebuild cost during rework. Takes:
     the preview is deleted; the next `/validate-epic` restores
     `[render preview]` and rebuilds once. Risk: Low — the teardown is
     the same one `/validate-epic` runs and is reversible.
   - **Push now (rebuild)**: push with the switches on. Puts: the preview
     tracks this commit. Takes: a full CI run (plus a Render rebuild if the
     title carries `[render preview]`) per push. Risk: Low — it only costs
     CI and build minutes.
   - **Defer the push**: skip pushing. Puts: no cost now. Takes: the
     remote lacks this commit until pushed. Risk: Low — the bead is already
     committed and labeled.

   Deferred: tell the operator to run `git push -u origin <branch>` later
   (`/validate-epic` pushes at its pre-flight anyway). Report the push as
   deferred in the progress line and Result Block.

```
→ Committed <sha> on <branch>, <pushed | pushed (switches turned off) | push deferred>
```

## 3a. Trunk mode: push, PR, CI, review

Replaces steps 3.5 and 3.6 when `<epic>` is `none`. The commit (3.1 to 3.4)
is the same.

1. **Push.** `git push -u origin <branch>`; the pre-push hook runs, never
   bypass it. A red hook is fixed (new commit or ACTION round), not skipped.
2. **Open the PR** as the worker account (the
   `.agents/plugins/gembaflow-flow/hooks/ensure-github-account-agy.sh` hook switches it):
   - Title: `[<id>] <commit subject>`. The title must not contain
     `[render preview]` unless the opt-in rule adds it on purpose: operator
     asked for it, or the change is user-facing and a reviewer needs to see it
     (`docs/EPIC-BRANCH-WORKFLOW.md` § "Preview environments", "Title
     guard"); never by default. Before `gh pr create`, strip or rephrase any
     tag text inherited from the commit subject (for example "render-preview
     tag"), then add the tag only if the opt-in rule says so.
   - Body: `Bead: <id>` (never `Closes #N`), an "Interpretation notes"
     section if the bead conflicted with repo reality, summary, changes,
     testing (the local gates from 3.1, the review rounds and rulings from
     the summary note), and the attribution line for this session, if any.
   - Label: copy the bead's `safety:*` label (`gh pr edit <N> --add-label`).
3. **Label the bead and record the PR.**
   ```bash
   bd update <id> --add-label in-review --add-label "pr:<N>" --json
   bd comment <id> "PR: <url>"
   ```
   Do not add `committed` or `commit:*`; those are epic-mode labels that
   `/validate-epic` reads.
4. **Watch CI.** `gh pr checks <N> --watch`. On failure, fix, rerun the local
   gates, push as a new commit, and watch again; at most 3 fix attempts. If
   CI is still red after 3, do not hand off: leave an escalation comment on
   the PR, report `Status: CI red`, and stop.
5. **Hand off to `pr-reviewer` on green CI.** Launch the `pr-reviewer` agent
   with the PR number and wait for its GO / NO-GO. This is the same handoff
   `/work-ticket` makes, and the choice is deliberate: the pre-push loop is a
   zoomed-in, local review of the bead's diff, while `pr-reviewer` is the
   independent, PR-level gate that also sees CI results and the final diff
   as GitHub renders it, and the `main` ruleset's required approving review
   needs a verdict on the PR in any case. Skipping the handoff would only
   move that review to a human. Never merge, never `bd close`.
   - GO: report it; the human merges.
   - NO-GO: report the required changes and stop. Rework with
     `/deliver <id> --resume` (see Status above).

   **Log or file the reviewer's Suggestions (any verdict, GO or NO-GO).**
   `pr-reviewer` runs here as a nested subagent without Memory MCP write tools or
   orchestrator handoff capability. `/deliver` runs at the orchestrator level
   and routes non-blocking `Suggestions` per
   `.agents/plugins/gembaflow-flow/skills/project-memory/references/sop-review-suggestions-to-memory.md`:
   - Trigger: the reviewer's Result Block lists Suggestions or recommends a
     prioritizer handoff. If it does neither, skip silently: no writes and no
     progress line.
   - Action (default `"reviewSuggestionsTarget": "memory"`): log each
     non-blocking `polish`/`refactor` Suggestion to Memory MCP as a topic-keyed
     `Suggestion-<domain>-<short-name>` (`ReviewSuggestion`,
     `origin: <repo> · YYYY-MM-DD · /deliver`,
     `originated_in -> Project-<repo>`), searching first to deduplicate and
     bump occurrences. Do **not** auto-run `/review-to-tickets <PR>` (keep it
     only as an explicit manual escape hatch or when configured to `"beads"`).
   - Exceptions (`bd create` / `/review-to-tickets <PR>`): if any Suggestion is
     `hardening`/security, hits **2+ occurrences** across beads/PRs (closing the
     entity with paired `delete_observations("status: open")` +
     `add_observations("status: promoted:<new-id>")`), `"reviewSuggestionsTarget"`
     is `"beads"`, or Memory MCP is unavailable, file a backlog bead.
   - Relay logged `Suggestion-*` names (and any promoted bead IDs) in the
     progress line below. Nothing here merges or closes a bead.

```text
→ Pushed <branch>, opened PR #<N>, labeled <id> in-review + pr:<N>
→ CI green (<k> fix attempt(s)); pr-reviewer verdict: <GO | NO-GO>
→ Reviewer Suggestions logged to Memory MCP: <entity names>   [only when logged]
→ Follow-ups filed from reviewer Suggestions: <ids> (<scope-impact line>)   [only when promoted/filed]
```

## 4. What next

Trunk mode: skip the epic items below; the next step is the human merge (on
GO) or `/deliver <id> --resume` (on NO-GO).

- If the bead has `checkpoint:preview`, recommend:
  `/validate-epic <epic> --checkpoint`.
- List what can go next: `./scripts/epic-ready.sh <epic>`. If that list is
  empty and every child is `committed` or closed, recommend
  `/validate-epic <epic>` (if any committed child carries `needs:record`,
  run the recording-window checklist in `docs/EVAL-SPEC.md` §13 — including
  `npm run eval -- fixture-drift` — before `/validate-epic <epic>`).
- Mention `/explain-bead <next-id>` for the top candidate (bare
  `/explain-bead` explains it; resolution rule in
  `.agents/plugins/gembaflow-flow/skills/explain-bead/SKILL.md`).

Finish with the concise progress lines, a brief summary of what changed (plus PR/follow-up/deferred-bead status if any), and the remaining ready beads (or merge/resume guidance in trunk mode) — without a trailing `Result:` block.
