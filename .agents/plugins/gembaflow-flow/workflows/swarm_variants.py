"""Antigravity run_workflow orchestrator for /swarm-variants (Phase 3 fan-out).

Runs N github-ticket-worker agents concurrently, each inside an Antigravity-managed
`workspace="share"` working copy (shared .git object store, isolated working tree,
auto-cleaned when the workflow ends — zero orphan worktree directories).

PR creation stays serialized in the calling orchestrator (Phase 4) so `gh auth switch`
never races across parallel variants. Because `workspace="share"` shares the parent
repository's `.git` store, branches committed inside a worker are visible to the
parent orchestrator even if a sandboxed worker cannot push directly over the network.
"""

import json

bead_id = args["bead_id"]
bead_title = args["bead_title"]
bead_description = args["bead_description"]
variants = args["variants"]

if not (2 <= len(variants) <= 5):
    raise ValueError(f"Expected 2..5 variants, got {len(variants)}")

WORKER_RESULT_SCHEMA = {
    "type": "object",
    "required": [
        "letter",
        "branch",
        "status",
        "pushed",
        "commit_sha",
        "title",
        "body",
        "build_status",
        "failure_summary",
        "fork_impact",
        "runtime_protected_paths",
    ],
    "properties": {
        "letter": {"type": "string"},
        "branch": {"type": "string"},
        "status": {"type": "string", "enum": ["ready-to-open-PR", "failed"]},
        "pushed": {"type": "boolean"},
        "commit_sha": {"type": "string"},
        "title": {"type": "string"},
        "body": {"type": "string"},
        "build_status": {"type": "string", "enum": ["green", "red"]},
        "failure_summary": {"type": "string"},
        "fork_impact": {"type": "string"},
        "runtime_protected_paths": {
            "type": "array",
            "items": {"type": "string"},
        },
    },
}


def build_worker_prompt(variant):
    letter = variant["letter"]
    branch = variant["branch"]
    brief = variant["brief"]
    return f"""Swarm variant-{letter} for bead {bead_id} ({bead_title}).

You are running in **Antigravity Swarm Mode** inside an isolated `workspace="share"` working copy.

Inputs:
- `bead_id`: {bead_id}
- `branch`: {branch}
- `swarm-mode`: true
- `workspace`: shared git dir (your current working directory is already isolated from other variants)

Bead description:
{bead_description}

Variant-{letter} implementation brief:
{brief}

Required steps:
1. Create and switch to your assigned branch off `origin/main`:
   `git checkout -b {branch} origin/main`
2. Implement ONLY this variant's angle within the bead's scope.
   - Follow `AGENTS.md` and `github-ticket-worker` NON-NEGOTIABLE PROTOCOL.
   - Do NOT select another bead, do NOT claim or mutate `bd` state, do NOT run `gh pr create`, do NOT run `gh pr merge`, and do NOT commit to `main`.
3. Run the local quality gates (`npm run lint`, `npm run typecheck`, `npm test`).
4. Commit your changes with a conventional commit carrying `Bead: {bead_id}` in the trailer.
   - If tests fail, still commit the variant so the orchestrator can open it labeled `swarm-failed` (failures are information, not garbage).
5. Attempt `git push -u origin {branch}`. If network push is blocked by sandbox in this workflow context, set `pushed: false` and include the exact `commit_sha` — the parent orchestrator shares your `.git` object store and will push the branch serially in Phase 4.
6. Return your structured result via `finish` with:
   - `title`: prefixed with `[swarm-{letter}]` (add `[render preview]` if user-facing UI/API changed)
   - `body`: standard PR body citing `Bead: {bead_id}` (never `Closes #N`)
   - `build_status`: `"green"` or `"red"`
   - `failure_summary`: concise paragraph if red, else `""`
   - `fork_impact`: downstream fork note or `"none"`
   - `runtime_protected_paths`: list of any runtime-protected paths touched (or `[]`)
"""


phase(f"Swarm Fan-Out ({len(variants)} variants for {bead_id})")
log(f"Launching {len(variants)} isolated workspace='share' workers for {bead_id}")

results = await parallel(
    variants,
    lambda v: agent(
        build_worker_prompt(v),
        schema=WORKER_RESULT_SCHEMA,
        role=f"Variant {v['letter']} ({bead_id})",
        type_name="github-ticket-worker",
        workspace="share",
    ),
)

phase("Collect Variant Results")
for r in results:
    log(
        f"Variant {r['letter']}: status={r['status']} build={r['build_status']} "
        f"branch={r['branch']} sha={r['commit_sha'][:7]} pushed={r['pushed']}"
    )

print(json.dumps({"bead_id": bead_id, "variants": results}, indent=2))
