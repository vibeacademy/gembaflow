---
name: validate-epic
description: "Deploy the epic branch to a PR preview, run Playwright BDD + browser visual smoke check against it, and (full mode, on pass) launch epic-reviewer"
---

Validate an epic in the epic-branch workflow: open or reuse the epic PR,
switch the preview on, run the Playwright BDD suite and an automated `browser`
visual smoke check against the deployed preview, record the result, and in full
mode hand a passing epic to `epic-reviewer`. Re-running after the PR is merged
closes the beads.

Optional flag: `--skip-visual` skips the `browser` visual smoke check when an
epic touches eval/backend/docs only or browser access is unavailable.

Spec: `docs/EPIC-BRANCH-WORKFLOW.md`. Read it first if you have not this
session.

Arguments: the arguments passed to `/validate-epic` (an epic id, optionally `--checkpoint` and/or `--skip-visual`).

## Modes

| Mode | When | PR state | After BDD |
|---|---|---|---|
| `--checkpoint` | A bead labeled `checkpoint:preview` just committed; mid-epic | Draft | Preview torn down (unless the operator keeps it); no PR review |
| full (default) | Every child bead is committed | Draft until BDD passes, then ready for review | Preview stays up for the human; `epic-reviewer` runs on pass |
| closure (automatic) | The epic PR is already merged | Merged | Closes every child bead and the epic |

## Critical rules

1. Never push to `main`, never `--no-verify`, never merge. Humans merge.
2. Never hardcode the preview URL (AGENTS.md critical rule 8). Discover it
   (step 6).
3. `epic-reviewer` runs only after BDD passes on the PR's current head commit.
4. Close beads only in closure mode, after `gh pr view <N> --json state,mergedAt`
   confirms the merge (AGENTS.md critical rule 10).
5. Every bd parse uses `--json` and follows `docs/BEADS-CONVENTIONS.md` §
   "Script conventions". New beads always get `--no-inherit-labels`.

Report progress with `→` / `✗` lines (AGENTS.md "Agent Output Format").

## 0. Find the PR, pick the mode

1. `bd show <epic> --json`: must exist and have `issue_type` `epic`.
2. Find the branch: local or remote `epic/<epic>-*`. None: stop ("nothing
   delivered yet — run `/deliver`").
3. `gh pr list --head <branch> --state all --json number,state,isDraft,title,mergedAt`.
   If a PR for the branch is `MERGED`, go to **Closure** and skip everything
   else.

## 1. Pre-flight (fail closed)

1. **Branch and tree.** Switch to the epic branch. Commit any pending
   session journals first as their own `docs(journal)` commit, per
   `docs/EPIC-BRANCH-WORKFLOW.md` § "Session journals ride along" (before
   the export sync below). `git status --porcelain` may show only `.beads/issues.jsonl` and `.beads/interactions.jsonl`
   (bd's auto-exports; see `docs/BEADS.md`). Anything else: stop and show it.
   Commit whichever of the two is modified:
   `chore(beads): sync tracker export` (with the session's attribution
   trailer, if any).
2. **Children.** `bd list --parent <epic> --status all --limit 0 --json`. Classify each child:
   - delivered: closed, or `in_progress` with `committed`
   - in flight: `in_progress` without `committed`
   - pending: `open` (including `rework`)

   Full mode: every child must be delivered. Otherwise list the stragglers
   and stop, recommending `/deliver <id>` (or `--checkpoint` if the operator
   wants a preview now). If any child carries `needs:record`, confirm the
   epic's batched recording window is complete per `docs/EVAL-SPEC.md` §13
   (including `npm run eval -- fixture-drift`, 0-miss `core:recorded` replay,
   and `npm run validate`) before pushing.
   Checkpoint mode: none may be in flight, and at least one is delivered.
3. **Local gate.** Spend nothing remote until local is green:
   ```bash
   npm run lint && npm run typecheck && npm test && npm run validate && npm run test:bdd
   ```
   (`validate` runs the CI validators; see `docs/EPIC-BRANCH-WORKFLOW.md`
   § "Local CI gate".)
   (`test:bdd` without `BASE_URL` runs against a local dev server. On first
   use run `npx playwright install chromium`.) Red: stop and show the failure.
4. **Rebase onto main.**
   ```bash
   git fetch origin
   git rebase origin/main
   ```
   On conflicts: `git rebase --abort`, show the conflicting files, and stop.
   The operator resolves; never resolve conflicts silently.
   After a rebase that moved commits, re-run the local gate, then refresh
   the commit labels (the shas changed):
   ```bash
   git log --format='%h%x09%(trailers:key=Bead,valueonly,separator=%x2C)' origin/main..HEAD
   ```
   For each bead, remove its old `commit:*` labels and add one per current
   commit carrying its trailer.
5. **Push.** `git push --force-with-lease -u origin <branch>` (the pre-push
   hook runs). Record `HEAD_SHA=$(git rev-parse HEAD)`.

```
→ Pre-flight: <n> beads delivered, rebased on main, pushed <short sha>
```

## 2. PR and preview switches

1. **Repo labels** (idempotent):
   ```bash
   gh label create deploy-preview --color 0E8A16 --description "Epic-branch: run preview CI + deploy" 2>/dev/null || true
   gh label create bdd:pass --color 0E8A16 --description "Playwright BDD passed on the preview" 2>/dev/null || true
   gh label create bdd:fail --color B60205 --description "Playwright BDD failed on the preview" 2>/dev/null || true
   ```
2. **Open the PR if none is open.** The account hook routes `gh pr create`
   to the worker account, but do not rely on it alone: run
   `gh auth switch --user "${GEMBAFLOW_WORKER_ACCOUNT:-{{bot.worker}}}"` first and
   `gh auth switch --user "${GEMBAFLOW_REVIEWER_ACCOUNT:-{{bot.reviewer}}}"`
   immediately after the create attempt, whether or not `gh pr create`
   succeeds.
   Always open it as a draft; full mode marks it ready only after BDD passes.
   - Title: `<type>(<scope>): <epic title> [render preview]`
   - Body:
     ```markdown
     ## Epic
     Epic: <epic-id> — <title>

     <2-4 line summary of the epic's goal>

     ## Beads
     Bead: <id> — <title> (<short sha>)
     Bead: <id> — <title> (<short sha>)

     ## Validation
     Playwright BDD runs against this PR's preview via `/validate-epic`;
     results are posted as comments. Merge with rebase-merge or merge
     commit, never squash (docs/EPIC-BRANCH-WORKFLOW.md).
     ```
     End with the session's PR attribution line, if any.
   - Labels: the most restrictive child `safety:*` class
     (`hot` > `reversible` > `flagged` > `internal`).
3. **Existing PR:** refresh the `## Beads` section of the body
   (`gh pr edit --body-file`) so it lists every delivered bead.
4. **Switch the preview on**, title tag first, then the label (the label
   starts the GitHub chain, which waits for Render's preview service). Capture
   a UTC timestamp immediately before adding `deploy-preview` so step 3 can
   ignore earlier `preview-label.yml` runs:
   ```bash
   gh pr edit <pr> --title "<title without tag> [render preview]"
   LABEL_ADDED_AT=$(date -u +%Y-%m-%dT%H:%M:%SZ)
   gh pr edit <pr> --add-label deploy-preview
   ```

```
→ PR #<pr> (draft), preview switches on
```

## 3. Wait for the preview

1. Find the run started by the label and watch it. It is a **Preview Label**
   run (`preview-label.yml`, which calls `preview-deploy.yml`), not a
   Preview Deploy run; the latter's runs for this commit (from `opened` or
   the push) were gated off before the label existed. Initial `safety:*`
   labels applied by `gh pr create` also emit an earlier `skipped`
   `preview-label.yml` run for the same commit, so filter to the newest
   non-`skipped` run created at or after `$LABEL_ADDED_AT` (in-progress runs
   have `conclusion: null`, which passes `.conclusion != "skipped"`):
   ```bash
   gh run list --workflow preview-label.yml --commit "$HEAD_SHA" \
     --json databaseId,status,conclusion,createdAt --limit 10 \
     --jq '[.[] | select(.conclusion != "skipped" and .createdAt >= "'"$LABEL_ADDED_AT"'")] | sort_by(.createdAt) | reverse | .[0].databaseId // empty'
   gh run watch <id> --exit-status
   ```
   It can take a minute to appear: poll the `gh run list` query every 15
   seconds for up to 3 minutes until a matching run ID appears. If the label
   was already on the PR (re-run after a push), there is no label event; use
   the newest `preview-deploy.yml` run for the commit instead. If the switches
   were off (checkpoint teardown, or `/deliver` turned them off), step 2 just
   added the label, so the Preview Label run above is the right one. Then
   confirm the "Deploy to Render Preview" job actually ran:
   `gh run view <id> --json jobs --jq '.jobs[] | select(.name | endswith("Deploy to Render Preview")) | .conclusion'`
   must be `success`. `skipped` means a gate stopped it (docs-only diff,
   missing title tag, Render not configured): report which, then go to
   URL discovery's operator fallback. On failure, show
   `gh run view <id> --log-failed | tail -50` and stop.
2. **Discover the URL** (never construct it). In order:
   - the newest PR comment starting with `## Preview Deployment`: the
     `| Preview URL | <url> |` row. Read its `| Branch database | ... |` row
     too (`branch`, `none (core disabled)` or `unknown (isolation not
     applied)`); step 4 uses it;
   - Render's GitHub deployment for the branch:
     `gh api "repos/{owner}/{repo}/deployments?ref=<branch>"`, then the
     newest status's `environment_url`;
   - if neither yields a URL (for example, Render secrets are not
     configured, so the deploy job was skipped): ask the operator
     (ask_question, header `Preview URL`) to paste the URL via "Other",
     or stop. Do not fall back to localhost: that is not a preview
     validation.
3. **Wait until it serves.** Poll `<url>/api/health` every 15 seconds for up
   to 10 minutes until it returns 200 (free-plan previews cold-start
   slowly).

```
→ Preview ready at <url>
```

## 4. Run BDD against the preview

**Branch database gate (branch-db-gate).** Before running BDD, read the `Core
database` row from the `## Preview Deployment` comment (mechanism:
`docs/CI-CD-GUIDE.md` "Preview env isolation"). If it is `none (core
disabled)`, `unknown (isolation not applied)`, any other value, or a missing
row (anything except `branch`), treat it as FAIL: the preview has no
isolated database (or may run on the demo env). Do not run the core scenarios
and do not report PASS. Post this gate-FAIL comment (marker first), set
`bdd:fail`, tell the operator to fix the Supabase branch or the env update
(see the workflow's `::warning::` / `::error::`), and stop:

```markdown
<!-- bdd-results -->
## BDD Results: FAIL

| Field | Value |
|---|---|
| Branch database | <actual row value, or "missing"> |
| Passed / Failed / Flaky / Skipped | BDD not run: no branch database |
```

```bash
BASE_URL="<url>" npm run test:bdd
```

Read `test-results/bdd-results.json`: `stats.expected` (passed),
`stats.unexpected` (failed), `stats.flaky`, `stats.skipped`, and the failing
scenario titles and errors. Flaky (passed on retry) counts as passed but is
listed.

**Record the result:**

1. PR comment (`gh pr comment <pr> --body-file <file>`):
   ```markdown
   <!-- bdd-results -->
   ## BDD Results: <PASS | FAIL>

   | Field | Value |
   |---|---|
   | Mode | checkpoint / full |
   | Head | <short sha> |
   | Preview | <url> |
   | Branch database | branch |
   | Passed / Failed / Flaky / Skipped | <p> / <f> / <k> / <s> |

   ### Failures
   - <feature> › <scenario> — <first line of error>

   ### Flaky
   - <feature> › <scenario>
   ```
   The `<!-- bdd-results -->` marker must be the very first characters of the
   comment body, followed by the `## BDD Results:` line. A comment without
   the leading marker is ignored by `epic-bdd-gate`; one with the marker but
   a malformed `## BDD Results:` line fails the gate. Rule:
   `docs/EPIC-BRANCH-WORKFLOW.md` "Epic BDD gate".
2. Labels on the PR and on the epic bead: add `bdd:pass` or `bdd:fail` and
   remove the other. Do this AFTER the comment, and on the PR remove the
   label you are about to set before re-adding it (a no-op add fires no
   event), so the `epic-bdd-gate` check re-evaluates against the new comment.
3. `bd note <epic> "/validate-epic (<mode>) <PASS|FAIL> at <short sha>: <p> passed, <f> failed, <k> flaky. PR #<pr>."`

```
→ BDD on preview: <p> passed, <f> failed, <k> flaky
```

## 5a. On failure

Triage before asking. For each failing scenario, find the most likely bead:
the bead whose commit last touched the scenario's feature or step files, or
the code under test (`git log --format='%h %(trailers:key=Bead,valueonly)' origin/main..HEAD -- <paths>`).
Group failures by implicated bead, then ask the operator (ask_question,
one question per group, at most 4 per call). Options, recommended first:

- **Rework <bead-id>**: the bead goes back through `/deliver`.
  Puts: the fix is reviewed in context. Takes: one more review cycle.
- **New fix bead**: create `bd create "Fix: <scenario>" --type=task --parent <epic> --no-inherit-labels -l "effort:S,<bead's safety label>" --deps "discovered-from:<bead-id>"`.
  Puts: the original bead's history stays clean. Takes: one more bead to track.
- **Test is wrong**: the scenario, not the app, is at fault; handled as rework
  of the bead that wrote the scenario.
- **Environment flake**: re-run BDD once against the same preview. Only when
  the error is clearly infrastructure (timeouts on cold start, 502 from
  Render).

Apply the answers. Rework means:

```bash
bd update <id> --status=open --remove-label committed --add-label rework --json
bd note <id> "Rework from /validate-epic at <short sha>: <failing scenarios>. Operator chose: <option>."
```

Rework produces an additional commit carrying the same `Bead:` trailer; the
original commit is never rewritten.

Then: in checkpoint mode, tear down (step 6). In full mode, leave the
preview switches on and the PR in draft. Recommend `/deliver <id>` for the
first reworked or new bead, then `/validate-epic <epic>` again.

## 5b. Visual preview smoke check (`browser` subagent)

Runs automatically after a BDD PASS in both `--checkpoint` and full mode unless `--skip-visual` was passed (or the epic diff touches zero user-facing routes under `app/`, `components/`, or `public/`).

1. **Select target routes (max 5).** Inspect `git diff --name-only origin/main..HEAD` and map changed `app/**/page.tsx` or `components/` paths to concrete routes on the discovered Render preview `<url>`. Never substitute `localhost`.
2. **Delegate to `browser` subagent.** Call `invoke_subagent` with `TypeName: "browser"`, `Model: "flash"`, `Role: "Preview Visual Verifier"`, passing `<url>`, the route list, and this checklist:
   - Load each route on `<url>` at desktop (~1280px) and mobile (~390px) viewports using synthetic test inputs (never enter real credentials).
   - Confirm CSS/layout renders cleanly (no unstyled flash, no horizontal overflow, no broken images) and zero unexpected console or uncaught page errors.
   - Verify user-facing pages, copy, and controls match acceptance criteria; capture screenshots and report `PASS` or `FAIL`.
3. **Verify against `BROWSER_HOST_FACTS`.** Cross-check the subagent's report against the host-injected `BROWSER_HOST_FACTS` system message (confirming the Render preview origin was visited and citing only listed screenshot paths). If blocked/unreachable, report `Visual check: BLOCKED` and ask the operator whether to grant access or proceed with `--skip-visual`.
4. **Record and triage.** Append `bd note <epic> "/validate-epic visual (<mode>) <PASS|FAIL|SKIPPED> at <short sha>: <routes>; <findings or clean>"`. Treat confirmed regressions as a step 5a failure group.

## 5c. On pass

**Checkpoint mode:** go to step 6. No PR review.

**Full mode:**

1. Make sure CI actually ran **and** passed on the head commit. Skipped
   checks pass branch protection but prove nothing (epic PRs skip CI without
   the label). Use the run watched in step 3:
   `gh run view <id> --json headSha,jobs --jq '{headSha, jobs: [.jobs[] | {name, conclusion}]}'`.
   `headSha` must equal `HEAD_SHA`, and every "CI Checks" job must be
   `success`, not `skipped`. Red: treat as a failure (5a) with the failing
   check as the "scenario".
2. `gh pr ready <pr>`.
3. Launch the `epic-reviewer` agent with the PR number, the epic id, and the
   BDD summary (passed/failed/flaky counts, preview URL).
4. On **GO**: tell the operator the PR is ready for a human merge with
   **rebase-merge or merge commit** (not squash), and that re-running
   `/validate-epic <epic>` after the merge closes the beads. The preview stays
   up for their own look; Render deletes it when the PR closes (or when the
   `[render preview]` title tag is removed).
5. On **NO-GO**: show the Required changes grouped by bead and ask the
   operator per group (ask_question), with the same options as 5a minus
   "Environment flake", plus **Disagree (override)**: record the operator's
   reason with `bd note <epic> "Operator override (NO-GO): <reason>"` and
   leave the decision to the human merger. The literal prefix
   `Operator override (NO-GO):` is the override record; Closure matches on it.
   Then apply the answers as in 5a and recommend the next `/deliver`. While
   the NO-GO stands, put the PR back to draft (`gh pr ready <pr> --undo`).

## 6. Checkpoint teardown

Ask once (ask_question, header `Preview`):

- **Tear down (Recommended)**: remove the label and title tag now. Render
  deletes the preview; later bead pushes to the draft PR cost nothing.
- **Keep it up**: leave it for the operator to explore by hand. Remind them
  that every push to the PR now rebuilds the preview until they run
  `/validate-epic <epic> --checkpoint` again or remove the label.

Tear down:

```bash
gh pr edit <pr> --remove-label deploy-preview
gh pr edit <pr> --title "<title without [render preview]>"
```

## Closure (PR already merged)

1. `gh pr view <pr> --json state,mergedAt,mergeCommit`. State must be
   `MERGED` with a `mergedAt`. Otherwise stop.
2. Read the epic's labels (`bd show <epic> --json`) and pick the provenance:
   - `verdict:go` and not `verdict:no-go`: reason suffix `after GO review`.
   - `verdict:no-go` alone (the operator overrode a NO-GO): first confirm
     the override record exists. `bd note` appends to the epic's single
     `notes` field (absent when empty), so check for a line starting with
     the 5b step 5 prefix:
     `bd show <epic> --json | jq -e '[(.[0].notes // "") | split("\n")[] | select(startswith("Operator override (NO-GO):"))] | length > 0'`
     - Found: reason suffix `over NO-GO by operator override`.
     - Missing (e.g. a human merged over the NO-GO without telling the
       agent): stop and ask the operator (ask_question). If they state
       the reason, record it with
       `bd note <epic> "Operator override (NO-GO): <reason>"`, then close
       with the suffix above. If they decline, close nothing. Never write
       override provenance without the record.
   - Both labels, or neither: stop and ask the operator how to word the
     provenance. Close nothing until they answer. Provenance must not claim a
     GO that didn't happen.

   For every child that is not already closed:
   `bd close <id> --reason="PR #<pr> merged to main (epic <epic>) <suffix>"`.
   If a child is not `committed` (it was never delivered), do not close it.
   List it and ask the operator whether to defer it
   (`bd update <id> --status=deferred`), move it to another epic, or leave
   it open.
3. Close the epic the same way, last, only if every child is closed or
   deferred.
4. Recommend deleting the local branch (`git branch -d <branch>`); the
   remote branch is the human's call.

---

End with the Result Block:

```
---

**Result:** <epic> <checkpoint PASS | checkpoint FAIL | PASS, epic-reviewer GO | PASS, epic-reviewer NO-GO | FAIL | closed>
PR: #<pr> (<draft | ready | merged>)
Head: <short sha>
Preview: <url | torn down>
BDD: <p> passed / <f> failed / <k> flaky
Visual check: <PASS | FAIL | SKIPPED | BLOCKED>
Verdict: <GO | NO-GO | not run>
Reworked / new beads: <ids or none>
Next: <command or "human merge">
```
