---
name: swarm-variants
description: "Run N parallel implementations of one ticket \u2014 swarm-planner produces N briefs, then N github-ticket-workers fan out via run_workflow in isolated workspace='share' copies, then PRs are opened serially. Human picks the winner."
---

> **Antigravity note:** Renamed from `/swarm` to `/swarm-variants` to avoid colliding with Antigravity's built-in `/swarm` command. Uses Antigravity's native `run_workflow` + `workspace: "share"` isolation (auto-cleaned, zero orphan worktrees).

Launch the `swarm-planner` agent to generate N distinct implementation briefs, then fan out N `github-ticket-worker` agents in parallel via `run_workflow` (`.agents/plugins/gembaflow-flow/workflows/swarm_variants.py`) — each in an Antigravity-managed `workspace: "share"` copy on its own branch — and open PRs serially in Phase 4.

> **Reference:** See `docs/plans/SWARM-COMMAND-PLAN.md` for the full design rationale (worktree isolation, Option-A serialization, Phase decomposition). See `docs/TICKET-FORMAT.md` for the 4 Power Sections format that the DoR check enforces, and AGENTS.md § "Work-Item Tracking (Beads)" for the canonical board-model mapping.

## Pre-Flight Verification (REQUIRED)

Before running any planner or worker, verify all checks below. STOP and report to the user if any fails.

1. **`gh` CLI authenticated** — `gh auth status` must succeed. Re-verify immediately before each `gh pr create` in Phase 4 — the account-switch hook can flip state mid-session.
2. **GitHub account is the configured worker bot** — Run `.agents/plugins/gembaflow-flow/hooks/ensure-github-account-agy.sh`. If only a personal account is active, STOP and instruct the user to fix.
3. **Beads tracker available** — Run `bd ready --json` and confirm it returns without error, and confirm `.beads/` exists. If either fails, STOP and report.
4. **Bead exists and is open** — `bd show <bead-id> --json` must return a non-closed bead.
5. **Definition of Ready** — The bead description contains all four Power Sections (A: Environment Context, B: Guardrails, C: Happy Path, D: Definition of Done), each non-empty. If any is missing, STOP and report which section(s). Do not invent missing content. See `docs/TICKET-FORMAT.md`.
6. **Bead is NOT already claimed** — Check `bd show <bead-id> --json`: if the status is already `in_progress` (claimed) or the bead carries an `in-review` label, STOP and report. The bead may be under solo `/work-ticket`; swarming on top of in-flight work would collide on branches and PRs.
7. **Variant count is valid** — `--variants` defaults to 3. Reject `--variants 1` (pointless — use `/work-ticket`). Reject `--variants 0`, negative, or `> 5`. Max 5 per design-doc decision #1.
8. **Release-freeze warning (not a block)** — If your team has a release-freeze, blackout window, or other coordination pause in effect, print a warning before the cost prompt. User may proceed.

## Critical Rules

1. **Verify Definition of Ready before launching any worker.** A swarm on a thin ticket produces N versions of the same misunderstanding. The planner enforces this; the command must not bypass.
2. **Print a cost estimate and require confirmation unless `--yes`.** N variants is N times the compute, N times the preview-build minutes, and N times the human review burden. The user must opt in explicitly each time, or pass `--yes` to skip the prompt.
3. **Serialize PR creation across variants.** Workers implement, test, commit, push *in parallel*, but `gh pr create` is invoked one variant at a time by the orchestrator. The worker bot account's auth-switch hook has no mutex; concurrent PR creation would race. (Design doc, Option A, v1 decision.)
4. **Refuse to run if the bead is already claimed.** Pre-flight check #6 handles this. Do not override.
5. **Never auto-merge any PR.** Variants are for human comparison. The human picks one and merges manually.
6. **Never auto-close losing variants in v1.** Failed comparisons stay open until the human (or a future `/swarm-variants-pick` command) closes them with a pointer to the merged winner.
7. **Default variant count: 3. Max: 5. Min: 2** (`--variants 1` is rejected — use `/work-ticket` instead).
8. **Failed-build variants get labeled `swarm-failed` and stay open.** A red CI run is information, not garbage. Do not delete or auto-close.
9. **Claim the bead ONCE (`bd update <bead-id> --claim` at Phase 2 start); label it in-review ONCE (at Phase 4 end).** Workers in swarm mode must NOT touch bd state — the orchestrator owns it. (See `.agents/plugins/gembaflow-flow/agents/github-ticket-worker.md` swarm-mode section.)
10. **Never spawn from inside a worker's worktree anything that must outlive that worker (re-reviewers, triage handoffs)** — when the parent's worktree is cleaned up, the child loses its filesystem mid-task and dies silently. Such agents are launched by the orchestrator at top level; bd/gh-only agents need no worktree at all. (Handoff anti-pattern 8.)

## Workflow

### Phase 1: Plan

1. Resolve `<bead-id>` and `N` (variant count) from arguments. Default N=3.
2. Print the cost estimate (see Reference: Cost Estimation Template).
3. If `--yes` was not passed, prompt the user `Proceed? (y/N)`. Abort on anything other than `y`.
4. Release-freeze warning: if the team has a release-freeze in effect, print the warning before the cost prompt (informational — does not block).
5. Invoke the `swarm-planner` agent via `invoke_subagent` with `(bead-id, N)`. Wait for it to complete.
6. The planner writes `reports/swarms/<bead-id>-briefs.md`. If the planner aborted on a failed DoR check, the command aborts here — report the missing sections and stop.
7. Print the briefs file path. Pause for human skim unless `--yes` was passed. The user reviews the briefs file, then resumes by responding `proceed` or aborts by responding `abort` or anything else.

### Phase 2: Claim and prepare variant specs

1. Claim the bead: `bd update <bead-id> --claim` (once — not N times).
2. Ensure `origin/main` is fresh (`git fetch origin main`).
3. For each variant letter `a, b, c, ...` up to N, compute the branch name:
   `feature/<bead-id>-{slug}-variant-{letter}` where `{slug}` is a short kebab-cased fragment derived from the bead title (max 5 words).
4. **Workspace isolation (Antigravity-native):** Do **not** manually run manual `git worktree add`. Antigravity's `workspace: "share"` gives each parallel worker its own working tree backed by the shared `.git` object store and cleans up automatically when the workflow completes. (If running without `run_workflow`, invoke `invoke_subagent` with `Workspace: "share"` per variant.)

### Phase 3: Parallel implementation (`run_workflow`)

1. Read the briefs file produced by the planner (`reports/swarms/<bead-id>-briefs.md`).
2. Call `run_workflow` with:
   - `ScriptPath`: `<repo-root>/.agents/plugins/gembaflow-flow/workflows/swarm_variants.py`
   - `Description`: `"Swarm {N} variants for <bead-id>"`
   - `Args`: `{ "bead_id": "<bead-id>", "bead_title": "<title>", "bead_description": "<description>", "variants": [{ "letter": "a", "branch": "feature/<bead-id>-{slug}-variant-a", "brief": "<brief a>" }, ...] }`
3. The workflow fans out all N `github-ticket-worker` agents concurrently via `parallel(...)`, each in `workspace="share"`, and returns structured `ready-to-open-PR` payloads (`letter`, `branch`, `commit_sha`, `pushed`, `title`, `body`, `build_status`, `failure_summary`, `fork_impact`, `runtime_protected_paths`).
4. Because `workspace="share"` shares the repository's `.git` object store, if a sandboxed workflow worker could not push over the network (`pushed: false`), its branch ref and `commit_sha` are already present locally for Phase 4 to push serially.

### Phase 4: Serialize PR creation + aggregate

1. Iterate through the workflow's variant results **one at a time**:
   - If `pushed` is `false`, push the variant branch now (`git push -u origin <branch>`).
   - Re-verify `gh auth status` shows the worker bot account (`{{bot.worker}}`).
   - `gh pr create --base main --head <branch>` with the worker-provided title and body.
   - Label the PR with `swarm-variant-{letter}`.
   - If the worker reported `build_status == "red"`, additionally label `swarm-failed`. The PR is opened regardless — failures are information.
2. Collect all N PR numbers. Each PR triggers a Render preview deploy and a Supabase branch DB automatically via the existing `preview-deploy.yml` plumbing — no manual provisioning needed.
3. Post the aggregate comment on the bead via `bd comment <bead-id>` (see Reference: Aggregate Comment Template). Content includes per-variant PR link, per-variant preview URL, per-variant brief summary, per-variant build status, and any runtime-protected-path flags surfaced by the workers' fork-impact sections. PR-side comments stay on GitHub as usual.
4. Label the bead in-review (once — not N times): `bd update <bead-id> --add-label in-review --add-label pr:<N>` for each opened PR number (the board renderer shows the highest `pr:` label), plus `bd comment <bead-id> "PRs: <url a>, <url b>, ..."` so the links are greppable in both directions.

### Phase 5 (human, not the command)

The command's job ends at Phase 4. The human:
1. Clicks through the PRs and their preview URLs.
2. Picks one variant, merges its PR via the normal flow.
3. Closes the losing PRs with a comment pointing at the merged winner. A future `/swarm-pick <letter>` command will automate this step (out of scope for v1).

## Usage

```
/swarm-variants gf-142                       # 3 variants (default)
/swarm-variants gf-142 --variants 5          # 5 variants (max)
/swarm-variants gf-142 --variants 4 --yes    # skip cost-prompt and brief-review pauses
/swarm-variants gf-142 --strategy ux         # hint passed to the planner
```

---

## Reference Material

### Cost Estimation Template

Print this before any work begins. The user can refuse here at zero cost.

```
/swarm-variants cost estimate — bead <bead-id> ({bead title})
  Variants:           {N}
  Planner compute:    ~$0.10 (one swarm-planner run)
  Worker compute:     ~$0.30 × {N} = ~${0.30 * N}
  Preview builds:     ~3 build-minutes × {N} = ~{3 * N} build-minutes (Render free tier ceiling ~500/month)
  Human review cost:  {N} PRs to compare side-by-side
  ────────────────────────────────────────
  Estimated total:    ~${0.10 + 0.30 * N} + ~{3 * N} build-minutes

Skip this prompt with --yes.
Proceed? (y/N)
```

Dollar figures are order-of-magnitude estimates, not invoices. Tune to the project's actual model + variant length over time. Build minutes assume a typical Render deploy; tune per-project once real swarm runs land.

### Workspace Isolation (`workspace: "share"`)

Antigravity's `workspace: "share"` creates a temporary working copy sharing the repository's `.git` object store for each variant worker, then cleans up automatically when the workflow finishes (no orphan worktree directories and no manual `git worktree remove` step).

Each variant checks out its pre-assigned branch (`feature/<bead-id>-{slug}-variant-{letter}`) off `origin/main`. Because `.git` is shared, commits on each variant branch survive workspace teardown so Phase 4 can verify/push branches and open PRs serially.

### Branch & PR Naming

- Branch: `feature/<bead-id>-{slug}-variant-{letter}` where `{slug}` is ≤ 5 kebab-cased words from the bead title.
- PR title: prefix with `[swarm-{letter}]` to make the variant set obvious in any PR list. Example: `[swarm-a] feat(ui): onboarding redesign — modal-confirm shape`.
- PR body: cites the bead (`Bead: <bead-id>`), per the standard PR-body convention.
- PR labels: `swarm-variant-{letter}` (always); `swarm-failed` (if the worker reported a red build).

### Account-Switch Serialization (Option A, v1)

Workers run `git push` in parallel — no conflict because each is on a distinct branch in a distinct worktree. PR creation is the only operation that hits the worker bot's auth-switch hook, and it is serialized by the orchestrator (one `gh pr create` at a time). This avoids the account-switch race entirely without requiring per-variant bot accounts (Option B) or hook-level mutexes (Option C). See `docs/plans/SWARM-COMMAND-PLAN.md` § "Handling the Shared Worker Account" for the full rationale.

### Aggregate Comment Template

Post on the bead via `bd comment <bead-id>` at end of Phase 4. Replace placeholders.

```markdown
## /swarm-variants summary — {N} variants

| Variant | PR | Preview | Build | Brief |
|---|---|---|---|---|
| **a** | #{PR_a} | [preview]({preview_url_a}) | {green/red} | {one-line brief summary} |
| **b** | #{PR_b} | [preview]({preview_url_b}) | {green/red} | {one-line brief summary} |
| **c** | #{PR_c} | [preview]({preview_url_c}) | {green/red} | {one-line brief summary} |

**Briefs file:** `reports/swarms/<bead-id>-briefs.md`

**Runtime-protected-path warnings:**
{If any variant touches a runtime-protected path (e.g., scripts/template-sync.sh), list them here with the variant letter and the path. Existing forks won't pick up that variant's fix on /upgrade until #371 (self-upgrade gap) ships. Otherwise: "none."}

**Next step:** Click through the previews to compare. Pick one, merge it. Close the others with a comment pointing at the merged winner (or wait for `/swarm-variants-pick`, landing in v2).
```

### Failure Modes

| Mode | Behavior |
|---|---|
| Planner aborts on DoR fail | Command exits before Phase 2. No worktrees created, no bd state changed. |
| User declines cost prompt | Command exits. No work done. |
| Worktree create fails for one variant | Clean up successful worktrees, abort, release the bead claim so bd state is restored. |
| One worker's build fails | That variant's PR is opened with `swarm-failed` label. Other variants proceed normally. Preview deploy still runs — failed builds may still render. |
| All workers' builds fail | Aggregate bd comment still posts. The bead still gets the `in-review` + `pr:<N>` labels. The human decides whether to merge, debug, or close-all-and-retry. |
| Account-switch race during PR creation | Should not happen given serialization. If it does, the second `gh pr create` will fail with an auth error; the orchestrator must `gh auth status` check, re-switch to the worker bot, and retry that variant's PR. |
| Render preview build fails for a variant | The PR still opens; the preview link in the aggregate comment notes "preview build failed" with the Render logs link. Other variants unaffected. |

### Output Format

Report each phase with a Progress Line, then end your output with a Result Block.

```
→ Pre-flight checks passed
→ Cost estimate confirmed
→ Phase 1: planner produced briefs (reports/swarms/<bead-id>-briefs.md)
→ Human reviewed briefs, proceeded
→ Phase 2: bead <bead-id> claimed (bd update --claim); {N} worktrees created
→ Phase 3: {N} workers launched in parallel
→ Phase 3: variant-a worker reported ready-to-open-PR
→ Phase 3: variant-b worker reported ready-to-open-PR
→ Phase 3: variant-c worker reported ready-to-open-PR
→ Phase 4: PR #M_a created (variant-a) — preview deploying
→ Phase 4: PR #M_b created (variant-b) — preview deploying
→ Phase 4: PR #M_c created (variant-c) — preview deploying
→ Phase 4: aggregate bd comment posted on <bead-id>
→ Phase 4: bead <bead-id> labeled in-review + pr:<N> per PR

---

**Result:** Swarm complete
Bead: <bead-id> — <title> — labeled in-review
Variants: 3 (a, b, c)
PRs: #M_a, #M_b, #M_c
Preview URLs: <link a>, <link b>, <link c>
Build status: a=green, b=green, c=red (swarm-failed)
Briefs: reports/swarms/<bead-id>-briefs.md
Runtime-protected-path warnings: none
Next step: human picks winner from preview comparison
```

If `/swarm-variants` aborts before Phase 4 completes, the Result Block should still print, naming the phase where it aborted and any state that needs manual cleanup (worktrees to remove, bead claim to release).
