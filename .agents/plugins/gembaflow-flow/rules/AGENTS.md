# Project Operational Memory Index

Durable lessons, patterns, and formatting preferences live in `.agents/plugins/gembaflow-flow/skills/project-memory/references/`:

- **Chat output format** (`feedback-chat-output-format.md`) — always format PRs and web URLs as clickable Markdown links (never backticks); omit `Result:` endmatter blocks in direct operator chat replies (keep `Result:` blocks only for subagent handoffs).
- **Review suggestions to memory** (`sop-review-suggestions-to-memory.md`) — by default (`"reviewSuggestionsTarget": "memory"` in `.gembaflow-config.json`), log non-blocking `/deliver` `DEFER` rulings and `pr-reviewer` / `epic-reviewer` `Suggestions` to Memory MCP as topic-keyed `Suggestion-<domain>-<short-name>` (`ReviewSuggestion`) entities linked via `originated_in -> Project-<repo>`. Keep `bd create` for `hardening`/security findings, stuck-bead deferred `ACTION`s, `>= 2` recurrence promotions, `"reviewSuggestionsTarget": "beads"`, or unavailable Memory MCP; close resolved/promoted/dismissed entities with paired `delete_observations("status: open")` + `add_observations("status: ...")`.

## Terminal Approval Ergonomics (Always-Allow Friendly)

- Whenever a command needs `BypassSandbox: true` (`bd`, `gh`, `git fetch`/`push`, `npm test`, `npm run validate`, `./scripts/epic-ready.sh`), invoke the binary directly as a single command with literal arguments — avoid chaining with `&&` / `;` / `||` and avoid `$(...)` or `$VAR`, which disable Antigravity's prefix-matching "Always Allow" generalization and force per-command re-prompts.
- Keep `gh auth switch --user ...` in its own call separate from `gh pr ...` so both commands stay prefix-matchable.
- Run read-only local checks and prep (`date`, `git rev-parse`, `npm run lint`, `npm run typecheck`, `jq`) inside the sandbox rather than chaining them onto unsandboxed commands.

## Shell Portability

- Never assume the operator's login shell is `bash`: when running multi-line or bash-specific syntax (arrays, process substitution `<(...)`, `[[ ... ]]`, `export FOO=bar cmd`, bash loops), invoke an explicit `bash -c '...'` script so `fish` and `zsh` environments behave identically.
