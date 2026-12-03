---
name: explain-bead
description: "Read-only ELI5 of a bead \u2014 what it is, what it delivers, why now, and where it lands in the code"
---

Explain one bead in plain language, in the terminal, so the operator can
decide whether to run `/deliver` on it. Optional and read-only. Part of the
epic-branch workflow (`docs/EPIC-BRANCH-WORKFLOW.md`).

Arguments: the arguments passed to `/explain-bead` (the bead id is optional; see "No id" below)

## Rules

1. **Read-only.** No code changes, no git changes, no GitHub calls. The only
   permitted write is `bd note <id> "..."` when `--note` is passed. The "No id"
   lookup runs only `git branch --show-current`, `bd show`, `bd list`, and
   `./scripts/epic-ready.sh`; "Gather" adds only `grep`, `rg` and `ls`. All
   read-only.
2. **Audience.** Follow the "Audience" and "Inline-Definition Convention"
   sections of `.agents/plugins/gembaflow-flow/skills/eli5/SKILL.md`: the reader is not an engineer;
   define each technical term inline on first use.
3. **No new information.** Every claim traces to the bead, its epic, its
   dependencies, or code you actually read. Import edges and test coverage
   you found with `grep` are facts; who would notice a change is an
   inference, and says so. A dependency's status (open, closed, merged) comes
   from `bd show` and `git log`, never from what a description says about it:
   descriptions go stale.
4. **Soft ceiling: 500 words**, excluding the "Where it lands" schematic.

## No id

When the arguments passed to `/explain-bead` has no bead id (only flags such as `--note`, or nothing),
explain the bead the workflow would recommend next. This is the single
canonical statement of the rule; other docs point here.

1. Read the current branch with `git branch --show-current`. If it starts
   with `epic/`, run `bd list --type=epic --status all --limit 0 --json` and
   choose the epic id for which the branch starts with `epic/<id>-` (longest
   matching id wins; for example `epic/gf-tcg-workflow-hardening` gives
   `gf-tcg`). Confirm with `bd show <epic-id> --json` that it is an epic. If
   nothing matches, stop and ask for a bead id.
2. Run `./scripts/epic-ready.sh <epic-id>` and take the **first line**
   (sorted by priority, then id; the same list `/deliver` step 4 uses).
   Explain that bead. The choice is mechanical: do not re-rank it.
3. If the script exits 2, report its error and stop. Never fall back to a
   guess.
4. If the list is empty, say so and stop. Point to `/validate-epic <epic-id>`
   when every child is `committed` or closed, otherwise find the
   in-flight bead with
   `bd list --parent <epic-id> --status in_progress --limit 0 --json`
   (children without the `committed` label are in flight) and name it. If
   there are none, recommend `/validate-epic <epic-id>`.
5. If not on an `epic/*` branch, or the epic cannot be resolved, stop and ask
   for a bead id. Do not fall back to `bd ready` across the whole tracker.

The first line of the output names the chosen bead and why, for example:
`Explaining gf-tcg.2 because it is first in ./scripts/epic-ready.sh gf-tcg
(priority P2, then id).` With an explicit id, the first line is just the
bead's id and title.

## Gather

```bash
bd show <id> --json                       # the bead
bd show <parent-id> --json                # its epic, if it has a parent
bd dep list <id> --json                   # what it is blocked by
bd dep list <id> --direction up --json    # what it unblocks
bd list --parent <parent-id> --status all --limit 0 --json            # siblings: what's done, what's left
```

Descriptions go stale, so check them. Run `bd show <other-id> --json` for
every other bead id the bead's text or notes name, and note its real status.
Then trace the code the bead will touch, one hop each way, so "Where it
lands" reflects the real codebase, not just the ticket text. Take the files
named in the bead's description; if none are named, find them by searching
for its key terms (`grep -rn "<term>" app components lib scripts __tests__`).
For each file `<path>` (for example `lib/auth/session.ts`), run:

```bash
git log --oneline -5 -- <path>            # recent changes, merged or not
grep -n '^import' <path>                  # callees: what it imports
grep -rnE '(from|import) "(\./|\.\./|[^"]*/)<basename>"' \
  app lib components --include='*.ts' --include='*.tsx'
                                          # callers: imports AND re-exports
grep -rlE '<basename>|<exported-name>' . --include='*.test.*' \
  --exclude-dir=node_modules              # unit tests that cover it
grep -rlwE '<exported-name>' e2e/features __tests__ 2>/dev/null
                                          # end-to-end / integration coverage
```

`<basename>` is the file name without its extension. The caller pattern
requires a path separator before it so partial names do not false-match. Read each hit and confirm the import really
resolves to `<path>` (same directory, or the path it spells out); drop the
ones that do not. A caller may import through an index file (`from
"../guards"`); follow that one extra step, and if the index re-exports the
file, show the caller once with the index noted. Do not chase further than
one hop.

Unit tests: list by name only the tests that contain a changed symbol or
import `<basename>`; give the rest as a count (for example "+8 other tests
mention it").

If the bead does not exist, or is closed, say so and stop.

## Output

Print exactly these sections:

### What it is

Two or three sentences. The problem, in everyday terms. An analogy is welcome
if it is accurate.

### What it delivers

A short bullet list of observable outcomes: what someone could see, click, or
run afterwards that they can't today. Translate the acceptance criteria;
don't copy them.

### Why now

- What this bead unblocks (dependents), and what was waiting on it.
- What it depends on, and whether those are already committed or closed.
- Where it sits in the epic: N of M children committed.
- Whether it is labeled `checkpoint:preview` (meaning a preview deploy and BDD
  run is worth doing right after it).

If nothing makes it urgent, say so plainly. "It's next in line" is an honest
answer.

### Where it lands

A plain-ASCII schematic of the change and its one-hop neighbours. Use only
`- | > < + [ ]` and letters (no emojis, no box-drawing characters). Fixed
layout, so every schematic reads the same:

- Callers on the left, one per line: `name --calls-->`.
- A `[ CHANGED ]` box in the middle holding the changed module.
- Callees on the right, one per line: `--uses--> name`.
- `checked by:` below, one check per line.
- Every line under 70 columns. Never wrap an arrow: if a path is too long,
  show the file name in the diagram and put the full paths on a `paths:`
  line below it.
- A caller that reaches the module through an index re-export is one line,
  with `(via path/index.ts)` on the line under it.

Example:

```text
  route.ts --calls--> +---------------+ --uses--> schema.ts
  (via auth/index.ts)     |   [ CHANGED ] |
  login-form.tsx --calls--> |  session.ts | --uses--> cookies.ts
                            +---------------+

  paths:       core/pipeline/route.ts, core/guards/*.ts
  checked by:  __tests__/session.test.ts   (unit)
               eval gate G2 (eval/gates/g2-session.ts)
               scenarios adv-g2-001..003
```

Add a legend line only if a symbol needs one. After the schematic, 3 to 5
lines naming the nearest neighbours that could feel the change and who would
notice (for example, a user-facing flow, a gate, a downstream bead). Label
those lines "Inference:", since only the import edges, test coverage and
dependency status (from `bd show` and `git log`) are facts. Define any
module or gate name a non-engineer would not know, inline, the first time.
If the bead touches no code (docs or config only), say so in one line and
skip the schematic.

### Before you /deliver

One to five bullets: questions the operator might want answered first, or
"Nothing blocking, ready to deliver." Fold in these one-liners where they
apply:

- **Reversibility**: its `safety:*` label (`hot` and `reversible` deserve
  care), database migrations, data changes, external side effects.
- **Re-record**: say whether it needs an eval re-record (a change to a core
  prompt, guard or persona does) and which gates in `docs/EVAL-SPEC.md` §10
  apply.
- **Unknowns**: vague acceptance criteria, a description that no longer
  matches the code, external services.

## --note

When `--note` is passed, also save the explanation on the bead:

```bash
bd note <id> "ELI5 (/explain-bead, <YYYY-MM-DD>): <What it is> <Why now> Lands in: <changed module> (nearest neighbour: <one neighbour>)"
```

Keep the note under 80 words. It is context for future readers, not the full
explanation.

---

End with the Result Block:

```
---

**Result:** Explained <id> — <title>
Chosen by: explicit id | top of epic-ready.sh <epic-id>
Epic: <parent-id or none>
Ready to deliver: yes | no — <reason>
Note saved: yes | no
```
