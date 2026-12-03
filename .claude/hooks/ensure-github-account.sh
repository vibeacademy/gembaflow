#!/bin/bash
#
# Claude Code PreToolUse Hook: GitHub Account Switcher
#
# Automatically switches to the correct GitHub account before PR creation
# and review operations. Prevents the wrong account from being attributed
# to automated work.
#
# Account model (configure these for your org):
#   - WORKER_ACCOUNT: Used for ticket work, commits, PRs
#   - REVIEWER_ACCOUNT: Used for PR reviews
#
# Configure via environment variables or edit the defaults below.
#

set -euo pipefail

# Dual-read shim for the agile-flow → Gemba Flow env-var rebrand.
# Prefers GEMBAFLOW_*, falls back to the deprecated AGILE_FLOW_*.
# See scripts/lib/env-compat.sh for the migration policy.
HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${HOOK_DIR}/../.." && pwd)"
# shellcheck source=../../scripts/lib/env-compat.sh
source "${REPO_ROOT}/scripts/lib/env-compat.sh"

WORKER_ACCOUNT="$(gf_worker_account)"
REVIEWER_ACCOUNT="$(gf_reviewer_account)"

# Read JSON input from stdin
input=$(cat)

# Extract tool name and command (for Bash tool)
tool_name=$(echo "$input" | jq -r '.tool_name // empty')
tool_command=$(echo "$input" | jq -r '.tool_input.command // empty')

# Determine required account based on tool
#
# Routing rules (narrow on purpose):
#   - `gh pr create`                     -> WORKER   (PR authorship)
#   - `gh pr review` / `gh pr comment`   -> REVIEWER (PR approval / review comments)
#   - all other gh commands              -> passthrough (no enforcement)
#
# Why so narrow: command patterns alone cannot reliably distinguish
# "issue created during work" (worker) from "issue created during review
# as a follow-up" (reviewer). (Work-item tracking is beads (`bd`), which
# is local and needs no GitHub account at all — the routing question
# only arises for `gh` commands.) Slash commands that need a specific
# account are responsible for calling `gh auth switch --user <account>`
# explicitly before those operations. This hook only enforces the two
# cases where the command name itself is unambiguous about which
# account should own it.
#
# Matching rules (command-only routing):
#   - A subcommand counts only when it is INVOKED: at the start of the command
#     or after ; & | ( ` or a newline (optionally behind VAR=value prefixes).
#     Mentions inside quotes (grep/jq/sed patterns, echo text) are read-only
#     and passthrough: they never switch the account. Heredoc body lines that
#     begin with the subcommand text still count as invoked (cannot be told
#     apart cheaply), which is what the next rule is for. At the start of the
#     command or after a separator the shell keywords
#     if/while/until/then/do/else/elif/time and { or ! may precede gh, and an
#     optional -R <repo> / --repo <repo> sits between gh and pr.
#   - If one command invokes BOTH a worker and a reviewer subcommand, the hook
#     refuses (exit 2) instead of silently picking one. Split the command:
#     write bodies to a file first, then post with --body-file in a separate
#     call.
# Known limits: a quoted regex alternation such as "x|gh pr comment" looks like
# an invoked command after the pipe; wrapper prefixes such as xargs or sudo
# before gh are not recognized and pass through unswitched.
required_account=""
case "$tool_name" in
  Bash)
    nl=$'\n'
    # Keywords/{/! must follow a separator and be followed by whitespace, so
    # words that merely end in them (/x/redo, undo) never match.
    invoke_prefix="(^|[;&|(\`${nl}])[[:space:]]*(([!{]|if|while|until|then|do|else|elif|time)[[:space:]]+)*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*"
    gh_pr='gh([[:space:]]+(-R[[:space:]]*|--repo[=[:space:]])[^[:space:]]+)?[[:space:]]+pr[[:space:]]+'
    invoke_end='([[:space:]]|$)'
    wants_worker=0
    wants_reviewer=0
    if [[ "$tool_command" =~ ${invoke_prefix}${gh_pr}create${invoke_end} ]]; then
      wants_worker=1
    fi
    if [[ "$tool_command" =~ ${invoke_prefix}${gh_pr}(review|comment)${invoke_end} ]]; then
      wants_reviewer=1
    fi
    if [[ $wants_worker -eq 1 && $wants_reviewer -eq 1 ]]; then
      echo "BLOCKED: this command invokes both PR creation (worker account) and PR review/comment (reviewer account)." >&2
      echo "Refusing to guess which account should run it." >&2
      echo "Split it: write any comment or review body to a file, then run each gh call in its own Bash command (post with --body-file)." >&2
      exit 2
    elif [[ $wants_worker -eq 1 ]]; then
      required_account="$WORKER_ACCOUNT"
    elif [[ $wants_reviewer -eq 1 ]]; then
      required_account="$REVIEWER_ACCOUNT"
    else
      exit 0
    fi
    ;;
  *)
    exit 0
    ;;
esac

# Get current active account
current_account=$(gh auth status 2>&1 | grep -B2 "Active account: true" | grep "Logged in to" | sed 's/.*account \([^ ]*\).*/\1/')

# Switch if needed
if [[ "$current_account" != "$required_account" ]]; then
  echo "Switching GitHub account from '$current_account' to '$required_account' for $tool_name" >&2

  if gh auth switch --user "$required_account" 2>&1; then
    echo "Successfully switched to $required_account" >&2
  else
    echo "ERROR: Failed to switch to $required_account account" >&2
    echo "Please ensure $required_account is authenticated: gh auth login --user $required_account" >&2
    exit 2
  fi
fi

exit 0
